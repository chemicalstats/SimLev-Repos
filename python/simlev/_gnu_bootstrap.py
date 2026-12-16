"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale (Gegenstück zu ``r/R/gnu_bootstrap.R``).

Diese Datei enthält: _NAN, _warn(), _seq_dates(), _data_cols(), _complete_rows(), _boot_data_check(), _ret_paar(),
  _extract_returns(), _R_NA_BED, _boot_numcols(), _colnames(), _names(), _values(), _as_numeric_col(), _stop(), _get().
Hüllen im Modul simlev._ext: src/_ext_gre.cpp (slc_ret_paar); Rechnung in slc_gre_ret.cpp, slc_gre_ret.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from collections.abc import Mapping
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from . import _ext
from ._r.rnum import r_median
from ._gnu_util import _kal_pfadtage
from ._gnu_data_prep import _is_numeric_col as _dp_is_numeric_col
from ._ipr_pruefen import chk_msg, chk_stop
from ._gnu_util import _fmt1
from ._gnu_util import _message

from ._gnu_util import _quiet


_NAN = _fmt.NA_REAL      # R's NA_real_ (alle Verwendungen hier sind NA; NaN: math.nan)


def _warn(text) -> None:
    _sw.warn(str(text), UserWarning, stacklevel=3)


def _seq_dates(start, n, cal, who):
    """Tage der Pfadzeilen ohne dates als datetime64[D] (seit 1.7.0 eine Pfadzeile = ein Handelstag; Kern
    ``sl_kal_pfadtage``): Abstände der Handelstage der Daten ``cal`` ab start (erster Tag mit dem Wochentag des ersten
    Datentags), ohne Kalender Montag bis Freitag; Hinweis mit dem ersten Pfadtag (bis 1.6.6 still Kalendertage ab start;
    R ``.pfad_tage``)."""
    s = np.asarray(start).astype("datetime64[D]").ravel()[0]
    day = _kal_pfadtage(int(n), float(s.astype(np.int64)), cal)
    out = day.astype(np.int64).astype("datetime64[D]")
    _message(chk_msg("kal.pfad_mofr" if cal is None else "kal.pfad_daten", who, str(out[0]) if out.size else "NA"))
    return out


def _data_cols(data):
    if isinstance(data, pd.DataFrame):
        return [str(c) for c in data.columns]
    return []


def _complete_rows(m) -> np.ndarray:
    if m is None:
        return None
    return ~np.isnan(m).any(axis=1)


def _boot_data_check(data, who="bootstrap"):
    """``data`` als Tabelle oder Matrix, nicht leer (R: ``.boot_data_check``)."""
    if not isinstance(data, pd.DataFrame) and not (isinstance(data, np.ndarray) and data.ndim == 2):
        chk_stop("ut2.boot_data", who)
    if data.shape[0] == 0:
        chk_stop("rs.data_leer", who)


def _ret_paar(b, a, art=1, bruch=None):
    """Quotient je Element über die gemeinsame Renditefunktion (core/slc_gre_ret.cpp, NaN-Regel von R): art 1 brutto b / a,
    art 0 einfach b / a - 1; Form von b. ``bruch`` (seit 1.7.0): je Zeile von b, Paar über eine Abschnittsgrenze -> NA."""
    bb = np.ascontiguousarray(b, dtype=np.float64)
    out = np.empty(bb.shape)
    br = None
    if bruch is not None:   # je Element in der Ordnung von bb (Zeilen nacheinander)
        br = np.ascontiguousarray(np.repeat(np.asarray(bruch, dtype=bool), bb.shape[1] if bb.ndim == 2 else 1))
    _ext.slc_ret_paar(bb.ravel(), np.ascontiguousarray(a, dtype=np.float64).ravel(), int(art), out.ravel(), br)
    return out


@_quiet
def _extract_returns(data, config, who="bootstrap"):
    """Renditematrix und Zusatzreihen extrahieren (R: ``.extract_returns``).

    Returns:
        dict mit ``ret`` (n x k), ``aux`` (n x a oder ``None``), ``aux_ratio``,
        ``aux_start`` (float-Arrays).
    """
    _boot_data_check(data, who)
    nrow = data.shape[0]
    nms = _data_cols(data)

    def get_col(col):
        if col not in nms:
            chk_stop("rs.spalte_fehlt", who, col, ", ".join(nms))
        # seit 1.6.4: bei doppelten Spaltennamen die erste Spalte wie R data[[col]] (vorher ein Gemisch beider)
        v = data.iloc[:, nms.index(col)] if isinstance(data, pd.DataFrame) else data[col]
        # seit 1.6.4: keine Kategoriespalte
        if isinstance(data, pd.DataFrame) and isinstance(v.dtype, pd.CategoricalDtype):
            chk_stop("spalte_faktor", who, col)
        return _as_numeric_col(v.to_numpy())

    ret = np.column_stack([get_col(ix["col"]) for ix in config["indices"]]) if config["indices"] else \
        np.zeros((nrow, 0))
    aux = aux0 = aux_ratio = aux_start = None
    aux_cols = _values(config["aux"]) if config["n_aux"] else []
    if config["n_aux"]:
        aux = np.column_stack([get_col(str(c)) for c in aux_cols])
        aux0 = aux
    naht = np.zeros(0, dtype=bool)
    if config["input"] == "prices":
        # Bruttorenditen aus Kursen (seit 1.7.0 im Kern); seit 1.7.0 keine Rendite über eine Nahtstelle der Episoden
        # von regime_subset() (Zeile entfällt, eigener Hinweis)
        from ._gnu_dependence import _sl_abschnitt, _sl_grenze
        gr = _sl_grenze(_sl_abschnitt(data))
        naht = gr[1:] if gr is not None else np.zeros(max(nrow - 1, 0), dtype=bool)
        ret = _ret_paar(ret[1:, :], ret[:-1, :], 1, naht if gr is not None else None)
        if aux is not None:
            aux = aux[1:, :]
    ok = _complete_rows(ret) & (True if aux is None else _complete_rows(aux))
    if not ok.all():
        nn = (~ok) & ~naht if naht.size == ok.size else ~ok
        if nn.any():
            _message("Hinweis: %d unvollständige Zeilen entfernt." % int(nn.sum()))
        ret = ret[ok, :]
        if aux is not None:
            aux = aux[ok, :]
    if not ret.shape[0]:
        chk_stop("rs.keine_zeile", who)
    bad = ~np.isfinite(ret)
    if bad.any():
        lin = np.flatnonzero(bad.ravel(order="F"))[0]
        r0, c0 = lin % ret.shape[0], lin // ret.shape[0]
        chk_stop("rs.nicht_endlich", who, config["index_names"][c0], int(r0) + 1)
    if aux is not None:
        okw = np.flatnonzero(ok)
        prev1 = (aux0[okw[0], :] if config["input"] == "prices" else aux[0, :]).copy()
        rows = (np.concatenate([[okw[0] + 1], okw + 2]) if config["input"] == "prices"
                else np.concatenate([[okw[0] + 1], okw + 1]))
        at = _get(config, "aux_type")
        anames = list(config["aux_names"])
        lvl = []
        if at is not None:
            lvl = [n for n, v in zip(_names(at) or [], _values(at)) if v == "level"]
        for a in lvl:
            j = anames.index(a)
            v = np.concatenate([[prev1[j]], aux[:, j]])
            b = np.flatnonzero(~np.isfinite(v) | (v <= 0))
            if len(b):
                _stop(chk_msg("m.get_col", a, str(aux_cols[j]), int(rows[b[0]]), # seit 1.6.5: fehlender Wert als "NA" wie R und Julia (bis 1.6.4 "NaN")
                         "NA" if math.isnan(float(v[b[0]])) else _fmt1(float(v[b[0]]))))
        nf = ~np.isfinite(prev1)
        prev1[nf] = aux[0, nf]
        den = np.vstack([prev1[None, :], aux[:-1, :]])
        aux_ratio = _ret_paar(aux, den)                  # seit 1.7.0 im Kern
        aux_start = prev1
    if (ret <= 0).any():
        chk_stop("rs.rendite_null", who)
    if r_median(np.abs(ret - 1).ravel(order="F")) > 0.5:
        _warn(chk_msg("b1.m_get_col"))
    # seit 1.6.5: Zeile von data (1-basiert) je Renditezeile (Regime-Fenster in Kalendertagen)
    src_rows = np.flatnonzero(ok) + (2 if config["input"] == "prices" else 1)
    return {"ret": ret, "aux": aux, "aux_ratio": aux_ratio, "aux_start": aux_start, "src_rows": src_rows}


_R_NA_BED = "missing value where TRUE/FALSE needed"


def _boot_numcols(data, config, who):
    """Spalten der Konfiguration nur als Zahlen (seit 1.6.4; R ``.boot_numcols``): Kategorie ->
    ``spalte_faktor``, sonst nicht numerisch -> ``spalte_typ``; eine Spalte nur aus NA zählt als Zahlenspalte.
    Fehlende Spalten meldet ``_extract_returns``."""
    nms = _data_cols(data)
    cols = [ix["col"] for ix in config["indices"]] + ([str(c) for c in _values(config["aux"])] if config["n_aux"] else [])
    for col in cols:
        if col not in nms:
            continue
        if isinstance(data, pd.DataFrame):
            v = data.iloc[:, nms.index(col)]
            if isinstance(v.dtype, pd.CategoricalDtype):
                chk_stop("spalte_faktor", who, col)
            # seit 1.6.5: auch object-Spalten, deren Werte ohne NA alle Zahlen (nicht logisch) sind
            ok = v.dtype.kind in "fiu" or (v.dtype.kind != "b" and bool(v.isna().all())) or \
                (v.dtype == object and _dp_is_numeric_col(v))
        else:
            ok = data.dtype.kind in "fiu"
        if not ok:
            chk_stop("spalte_typ", who, col, chk_msg("typ.numerisch"))


def _colnames(P):
    if isinstance(P, pd.DataFrame):
        return [str(c) for c in P.columns]
    return []


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_extract_returns"])


def _names(x):
    """``names(x)`` für benannte Vektoren (dict, Series) oder ``None``."""
    if isinstance(x, pd.Series):
        if isinstance(x.index, pd.RangeIndex):
            return None
        return [str(k) for k in x.index]
    if isinstance(x, Mapping):
        return [str(k) for k in x.keys()]
    return None


def _values(x):
    if isinstance(x, pd.Series):
        return list(x.to_numpy())
    if isinstance(x, Mapping):
        return list(x.values())
    if isinstance(x, (list, tuple, np.ndarray)):
        return list(np.asarray(x, dtype=object).ravel())
    return [x]


def _as_numeric_col(v) -> np.ndarray:
    a = np.asarray(v)
    if a.dtype.kind in "biuf":
        return a.astype(np.float64).ravel()
    out = []
    for z in a.ravel():
        try:
            out.append(_NAN if z is None else float(z))
        except (TypeError, ValueError):
            out.append(_NAN)
    return np.array(out, dtype=np.float64)


def _stop(text):
    raise ValueError(str(text))


def _get(x, name, default=None):
    """``x$name`` für dict-artige Objekte, Attribut-Objekte und ``None``."""
    if x is None:
        return default
    if isinstance(x, Mapping):
        v = x.get(name, default)
        return default if v is None else v
    try:
        v = x[name]
        return default if v is None else v
    except (KeyError, TypeError, IndexError, AttributeError):
        pass
    v = getattr(x, name, default)
    return default if v is None else v

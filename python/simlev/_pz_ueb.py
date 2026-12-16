"""Prüfzugang UEB: Funktionen, die nur die Tests rufen (aus _ueb_overfitting, _ueb_param_search)."""

import numpy as np

from . import _ext as _cext
from ._ipr_pruefen import chk_stop
from ._ipr_pruefen import quiet_fp
from ._ueb_overfitting import _f64

__all__ = [
    "_of_metric", "_of_psr", "_of_which_max_tol", "_of_rank_tol", "_of_p_adjust", "_of_p_adjust_log", "_seq_len_out"
]


def _of_metric(n, s1, s2, sdn, sl, metric, c1=None):
    """Kennzahl aus Summen-Statistiken (spaltenweise, auch Matrizen); Argumente
    ``s2``, ``sdn``, ``sl``, ``c1`` dürfen Funktionen sein (verzögerte Auswertung wie in R). Seit 1.7.0 rechnet der
    Kern (ueb_col_metric, ueb_of_metric, dieselbe Kennzahlfunktion wie overfit_pbo); hier nur die Auswahl der Summen."""
    def ev(v):
        return v() if callable(v) else v
    s1 = ev(s1)
    if metric == "sharpe":
        code, v, c = 0, ev(s2), (s1 if c1 is None else ev(c1))
    elif metric == "sortino":
        code, v, c = 1, ev(sdn), None
    elif metric == "geometric":
        code, v, c = 2, ev(sl), None
    elif metric == "mean":
        code, v, c = 3, None, None
    else:
        chk_stop("b2b.m_flat_na")
    a, b, cc = _f64(s1), (_f64(v) if v is not None else np.empty(0)), (_f64(c) if c is not None else np.empty(0))
    L = ((max(b.size, cc.size) if b.size and cc.size else 0) if code == 0 else (a.size if code == 3 else b.size))
    x_om = np.ascontiguousarray(np.asarray(np.concatenate([a, b, cc]), dtype=np.float64).ravel())
    o = np.empty(int(L + 1))
    _cext.ueb_of_metric(x_om, float(n), float(a.size), float(b.size), float(cc.size), float(code), o)
    o = o[:L]
    if all(np.ndim(z) == 0 for z in ((s1,) if code == 3 else (v,) if c is None else (v, c))):
        return o.reshape(())
    return o


def _of_psr(r, benchmark, ppy):
    """PSR ohne Prüfung (für ``sharpe_deflated``); seit 1.7.0 im Kern (ueb_sharpe_psr)."""
    o = np.empty(2)
    _cext.ueb_sharpe_psr(_f64(r), float(benchmark), float(ppy), 1.0, o)
    return float(o[0])


def _of_which_max_tol(v):
    """Erster Punkt, dessen Wert dem Höchstwert bis auf 1e-12 relativ gleicht (NA/NaN übergangen); None ohne Wert.
    Vergleich mit Toleranz (seit 1.6.5) über ``_near_eq`` aus _ent_sensitivity.py."""
    o = np.empty(2)
    x_v = np.ascontiguousarray(np.asarray(_f64(v), dtype=np.float64).ravel())
    _cext.por_rank_tol(x_v, 0.0, 1e-12, o)   # seit 1.7.0 im Kern (por_rank_tol); wie R ohne Treffer None
    i = o[1]
    idx = int(i)
    return None if idx <= 0 else idx - 1


def _of_rank_tol(v, j):
    """Rang des Punkts j unter den Werten ohne NA als Anteil (Rang - 0.5) / Anzahl, Gleichstand mit Toleranz."""
    o = np.empty(2)
    x_v = np.ascontiguousarray(np.asarray(_f64(v), dtype=np.float64).ravel())
    _cext.por_rank_tol(x_v, float(j + 1), 1e-12, o)   # seit 1.7.0 im Kern (por_rank_tol)
    return float(o[0])


def _of_p_adjust(p, method, M):
    """``p.adjust(p, method, n = M)`` ohne die bis 1.6.4 aufgefüllten Tests; BY-Faktor q = sum(1 / (1:M))
    (wie R ``.of_p_adjust``, Bit für Bit wie ``stats::p.adjust`` über die aufgefüllten Werte); seit 1.7.0 im Kern
    (por_p_adjust)."""
    p = _f64(p)
    o = np.empty(int(p.size))
    _cext.por_p_adjust(np.ascontiguousarray(np.asarray(p, dtype=np.float64).ravel()), float(M),
                       float(("bonferroni", "holm", "BY").index(method) + 1), 0.0, o)
    return o


def _of_p_adjust_log(lp, method, M):
    """Dasselbe im Log-Maßstab (für unterlaufende p): log der angepassten p-Werte, höchstens 0."""
    lp = _f64(lp)
    o = np.empty(int(lp.size))
    _cext.por_p_adjust(np.ascontiguousarray(np.asarray(lp, dtype=np.float64).ravel()), float(M),
                       float(("bonferroni", "holm", "BY").index(method) + 1), 1.0, o)
    return o


def _seq_len_out(frm, to, length_out):
    """``seq(from, to, length.out = n)`` für Doubles (seq.default; seit 1.7.0 C-Kern ``sl_r_seq_out`` über
    ``stats.seq_out``; bis 1.6.6 über ``seq.int``, bei überlaufender Spanne in den letzten Bits anders als R)."""
    from ._r.stats import seq_out
    return seq_out(frm, to, length_out)


quiet_fp(globals(), ["_of_metric"])

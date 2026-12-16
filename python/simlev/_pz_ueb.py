"""Prüfzugang UEB: Funktionen, die nur die Tests rufen (aus _ueb_overfitting, _ueb_param_search)."""

import numpy as np

from ._gnu_signals_core import research_vec as _research_vec
from ._ipr_pruefen import chk_stop
from ._ipr_pruefen import quiet_fp
from ._ueb_overfitting import _f64

__all__ = [
    "_of_metric", "_of_psr", "_of_which_max_tol", "_of_rank_tol", "_of_p_adjust", "_of_p_adjust_log", "_seq_len_out"
]


def _of_metric(n, s1, s2, sdn, sl, metric, c1=None):
    """Kennzahl aus Summen-Statistiken (spaltenweise, auch Matrizen); Argumente
    ``s2``, ``sdn``, ``sl``, ``c1`` dürfen Funktionen sein (verzögerte Auswertung wie in R). Seit 1.7.0 rechnet der
    Kern (research_vec op 16, dieselbe Kennzahlfunktion wie overfit_pbo); hier nur die Auswahl der Summen."""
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
    o = _research_vec(16, np.concatenate([a, b, cc]), [1.0, float(n), a.size, b.size, cc.size, code], L + 1)[:L]
    if all(np.ndim(z) == 0 for z in ((s1,) if code == 3 else (v,) if c is None else (v, c))):
        return o.reshape(())
    return o


def _of_psr(r, benchmark, ppy):
    """PSR ohne Prüfung (für ``sharpe_deflated``); seit 1.7.0 im Kern (research_vec op 14)."""
    return float(_research_vec(14, _f64(r), [float(benchmark), float(ppy), 1.0], 2)[0])


def _of_which_max_tol(v):
    """Erster Punkt, dessen Wert dem Höchstwert bis auf 1e-12 relativ gleicht (NA/NaN übergangen); None ohne Wert.
    Vergleich mit Toleranz (seit 1.6.5) über ``_near_eq`` aus _ent_sensitivity.py."""
    i = _research_vec(20, _f64(v), [0.0, 1e-12], 2)[1]   # seit 1.7.0 im Kern (op 20); wie R ohne Treffer None
    idx = int(i)
    return None if idx <= 0 else idx - 1


def _of_rank_tol(v, j):
    """Rang des Punkts j unter den Werten ohne NA als Anteil (Rang - 0.5) / Anzahl, Gleichstand mit Toleranz."""
    return float(_research_vec(20, _f64(v), [float(j + 1), 1e-12], 2)[0])   # seit 1.7.0 im Kern (op 20)


def _of_p_adjust(p, method, M):
    """``p.adjust(p, method, n = M)`` ohne die bis 1.6.4 aufgefüllten Tests; BY-Faktor q = sum(1 / (1:M))
    (wie R ``.of_p_adjust``, Bit für Bit wie ``stats::p.adjust`` über die aufgefüllten Werte); seit 1.7.0 im Kern
    (research_vec op 19)."""
    p = _f64(p)
    return _research_vec(19, p, [float(M), float(("bonferroni", "holm", "BY").index(method) + 1), 0.0], p.size)


def _of_p_adjust_log(lp, method, M):
    """Dasselbe im Log-Maßstab (für unterlaufende p): log der angepassten p-Werte, höchstens 0."""
    lp = _f64(lp)
    return _research_vec(19, lp, [float(M), float(("bonferroni", "holm", "BY").index(method) + 1), 1.0], lp.size)


def _seq_len_out(frm, to, length_out):
    """``seq(from, to, length.out = n)`` für Doubles (seq.default; seit 1.7.0 C-Kern ``sl_r_seq_out`` über
    ``stats.seq_out``; bis 1.6.6 über ``seq.int``, bei überlaufender Spanne in den letzten Bits anders als R)."""
    from ._r.stats import seq_out
    return seq_out(frm, to, length_out)


quiet_fp(globals(), ["_of_metric"])

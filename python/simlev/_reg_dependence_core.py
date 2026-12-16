"""Python-Hüllen gemeinsamer Rechenkerne (über ``simlev._ext``), Teilmodul.

Diese Datei enthält:
  hmm_em()
Hüllen im Modul simlev._ext: src/_ext_reg.cpp (hmm_em).
"""
from __future__ import annotations

import numpy as np

from . import _ext

__all__ = ["hmm_em"]


def hmm_em(X, k, mu, S, A, n_iter, tol, ridge):
    """Baum-Welch-EM aus einem Startwert (R: ``.hmm_em_core``, seit 1.5.0): ``None`` bei Fehler, sonst dict
    ``mu``, ``S`` (Liste k Matrizen), ``A``, ``p0``, ``ll``, ``filtered``, ``smoothed``, ``lB``, ``iter``, seit 1.7.0
    ``abbruch`` (1 = die Schleife endete an der Abbruchschranke)."""
    X = np.asarray(X, dtype=np.float64)
    Tn, d = X.shape
    k = int(k)
    f64 = lambda a: np.ascontiguousarray(np.ravel(np.asarray(a, dtype=np.float64), order="F"))  # noqa: E731
    mu_b = f64(np.asarray(mu, dtype=np.float64).reshape(k, d))
    S_b = np.ascontiguousarray(np.concatenate([f64(np.asarray(s, dtype=np.float64).reshape(d, d)) for s in S]))
    A_b = f64(np.asarray(A, dtype=np.float64).reshape(k, k))
    p0 = np.empty(k)
    out = [np.empty(Tn * k) for _ in range(3)]
    st, ll, it, ab = _ext.hmm_em(f64(X), Tn, d, k, mu_b, S_b, A_b, p0, int(n_iter), float(tol), f64(ridge), *out)
    if st:
        return None
    mat = lambda b, nr, nc: np.ascontiguousarray(b.reshape(nc, nr).T)  # noqa: E731
    return {"mu": mat(mu_b, k, d), "S": [mat(S_b[j * d * d:(j + 1) * d * d], d, d) for j in range(k)],
            "A": mat(A_b, k, k), "p0": p0, "ll": ll, "filtered": mat(out[0], Tn, k), "smoothed": mat(out[1], Tn, k),
            "lB": mat(out[2], Tn, k), "iter": it, "abbruch": ab}

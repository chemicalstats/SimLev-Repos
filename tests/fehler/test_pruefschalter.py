"""Prüfschalter SIMLEV_TEST_PARALLEL (nur für Tests; Kern sl_par_test in core/slc_gpa_prep.cpp): p (1 bis 9
ASCII-Ziffern, p >= 1) legt den Plan des parallelen Pfads fest: p Prozessoren, genau zwei gemessene Einheiten,
min(p, cores, Rest) Kinder mit max(1, p // Kinder) Kern-Threads, Kern-Threads ohne Mindestzahl von Elementen je Thread.
Ohne Variable oder mit einem anderen Wert keine Wirkung. Sollwerte unabhängig vom Plan: Quadrate,
qt(p, 2) = (2p - 1) / sqrt(2p(1 - p)) (geschlossene Form der t-Verteilung mit 2 Freiheitsgraden) und die Spiegelregel
von reset (jeder Pfadtag v_t oder 2 mu - v_t); dazu bitgleich mit und ohne Schalter (wie tests/fehler/test-pruefschalter.R).
"""
import contextlib
import os

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _gpa_lib, _pz_gzu
from simlev._r import parallel

V = "SIMLEV_TEST_PARALLEL"
fork = pytest.mark.skipif(not parallel.fork_available(), reason="Fork nur unter Linux")


@contextlib.contextmanager
def _schalter(p):
    alt = os.environ.get(V)
    if p is None:
        os.environ.pop(V, None)
    else:
        os.environ[V] = p
    try:
        yield
    finally:
        if alt is None:
            os.environ.pop(V, None)
        else:
            os.environ[V] = alt


def test_schalter_nur_gueltige_werte():
    with _schalter(None):
        ohne = _gpa_lib.nprocs()
    with _schalter("3"):
        assert _gpa_lib.nprocs() == 3
    with _schalter("123456789"):
        assert _gpa_lib.nprocs() == 123456789
    for w in ["", "0", "x", "2.5", "+2", " 2", "1234567890", "２"]:
        with _schalter(w):
            assert _gpa_lib.nprocs() == ohne, w


@fork
def test_schalter_fester_plan(capsys):
    soll = [i * i for i in range(1, 7)]
    f = lambda i: i * i  # noqa: E731
    with _schalter(None):
        assert parallel.par_lapply(range(1, 7), f, 1) == soll
    with _schalter("2"):
        assert parallel.par_lapply(range(1, 7), f, "auto") == soll
        assert parallel._PAR_LAST[0] == (2, 2, 1)      # gemessen 2, Läufe min(2, 2, 4), Threads 2 // 2
    with _schalter("3"):
        assert parallel.par_lapply(range(1, 7), f, 2) == soll
        assert parallel._PAR_LAST[0] == (2, 2, 1)      # cores = 2 begrenzt die Läufe; Threads 3 // 2

    def g(i):
        print("m%d" % i)
        return i
    for p in ("2", None):
        with _schalter(p):
            assert parallel.par_lapply(range(1, 6), g, "auto") == [1, 2, 3, 4, 5]
        assert capsys.readouterr().out == "".join("m%d\n" % i for i in range(1, 6))


def test_schalter_kern_threads_qt():
    p = (np.arange(1, 601) - 0.5) / 600               # 600 < 2 * 512: ohne Schalter ein Thread, mit p = 3 drei
    soll = (2 * p - 1) / np.sqrt(2 * p * (1 - p))
    with _schalter(None):
        q0 = np.asarray(_pz_gzu.qt(p, 2.0), dtype=float)
    with _schalter("3"):
        q3 = np.asarray(_pz_gzu.qt(p, 2.0), dtype=float)
    assert q3.tobytes() == q0.tobytes()
    assert np.max(np.abs(q3 - soll) / np.maximum(1.0, np.abs(soll))) < 1e-12


@fork
def test_schalter_bootstrap_reset():
    v = [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97]
    cfg = sl.bootstrap_config({"a": "a"})

    def lauf(p):
        with _schalter(p), contextlib.redirect_stderr(open(os.devnull, "w")):
            return sl.bootstrap(pd.DataFrame({"a": v}), cfg, method="reset", n=8, params={"p_break": 1}, seed=1,
                                cores="auto", progress=False)
    b0, b2 = lauf(None), lauf("2")
    P0 = [np.asarray(P, dtype=float) for P in b0["paths"]]
    P2 = [np.asarray(P, dtype=float) for P in b2["paths"]]
    assert len(P0) == len(P2) == 8 and all(a.tobytes() == b.tobytes() for a, b in zip(P0, P2))
    for P in P2:
        r = P[1:, 0] / P[:-1, 0]
        for t in range(8):
            assert round(r[t], 12) in (round(v[t], 12), round(2.0025 - v[t], 12))

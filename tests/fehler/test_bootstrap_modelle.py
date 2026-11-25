"""Modellverfahren des Bootstraps in Python (Gegenstück zu tests/methodik/test-bootstrap-modelle.R; Sollwerte und
Herleitungen dort): Langfrist-Varianz des MS-GARCH aus der stationären Verteilung, Rückfall der GARCH-Schätzung auf
konstante Schwankung, Spiegelung um das Spaltenmittel (reset), Kopplung joint und Abbruch mit Rat (evt),
Standardverfahren, gleichmäßige Pfadauswahl, Richtung und Wilson-Intervall der Studienauswertung."""
import contextlib
import io
import math

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _ext
from simlev import _lib_models as L
from simlev._signals_core import research_vec as rv


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        import warnings
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return f(*a, **k)


def _ms_unc(om, al, be, ga, P):
    n = 40
    reg = np.array([1, 2] * (n // 2), dtype=np.int32)
    f = lambda v: np.ascontiguousarray(np.asarray(v, dtype=np.float64))   # noqa: E731
    K = len(om)
    mu, phi, lam, unc, stat = (np.empty(K) for _ in range(5))
    delta, z, pn = np.empty(K * K), np.empty(n), np.empty(K, dtype=np.int64)
    _ext.slc_bst_ms_info(f(0.01 * np.sin(np.arange(1, n + 1))), reg, f(np.full(n, 1e-4)), f(om), f(al), f(be), f(ga),
                         np.asarray(P, dtype=np.float64).ravel(order="F"), 0, 0, 1, mu, phi, lam, unc, delta, z, stat, pn)
    return unc


def _ms_soll(om, al, be, ga, P):
    K = len(om)
    w, v = np.linalg.eig(P.T)
    pi = np.real(v[:, np.argmin(abs(w - 1))]); pi /= pi.sum()
    a = np.asarray(al) + np.asarray(ga) / 2
    A = np.zeros((K, K)); c = np.zeros(K)
    for k in range(K):
        r = np.linalg.solve(np.eye(K) - be[k] * P, np.eye(K)[:, k])
        c[k] = om[k] * (r @ pi); A[k, :] = a[k] * (P @ r)
    d = np.linalg.solve(np.eye(K) - A, c)
    q = np.column_stack([np.linalg.solve(np.eye(K) - be[k] * P.T, om[k] * pi + a[k] * (P.T @ d)) for k in range(K)])
    return np.diag(q / pi[:, None])


def test_ms_langfristvarianz():
    P0 = np.full((2, 2), 0.5)
    np.testing.assert_allclose(_ms_unc([1e-6, 4e-6], [0.05, 0.1], [0.9, 0.8], [0, 0], P0), [2.5e-5, 3.5e-5], rtol=1e-13)
    np.testing.assert_allclose(_ms_unc([1e-6, 4e-6], [0.03, 0.06], [0.9, 0.8], [0.04, 0.08], P0), [2.5e-5, 3.5e-5],
                               rtol=1e-13)
    P = np.array([[0.99, 0.01], [0.02, 0.98]])
    args = ([2e-6, 1e-5], [0.05, 0.1], [0.9, 0.8], [0.04, 0.08])
    np.testing.assert_allclose(_ms_unc(*args, P), _ms_soll(*args, P), rtol=1e-12)


def _frac2(n):
    t = np.arange(1, n + 1) * math.sqrt(2)
    return 0.01 * (t - np.floor(t) - 0.5) + 3e-4


def test_garch_rueckfall(capsys):
    e = _frac2(300)
    f = L.fit_garch11(e, quiet=True)
    assert "konstante Schwankung" in capsys.readouterr().err
    assert f["method"] == "konstant"
    np.testing.assert_allclose([f["mu"], f["omega"], f["persistence"], f["s2_init"]],
                               [e.mean(), e.var(ddof=1), 0, e.var(ddof=1)], rtol=1e-13, atol=0)
    b = _still(sl.bootstrap, pd.DataFrame({"a": np.full(120, 1.0003)}), sl.bootstrap_config({"a": "a"}),
               method="garch", n=1, seed=1, cores=1, progress=False)
    np.testing.assert_allclose(np.asarray(b["paths"][0])[:, 0], 100 * np.cumprod(np.r_[1, np.full(120, 1.0003)]),
                               rtol=1e-13)


def test_reset_spiegelung():
    d = pd.DataFrame({"a": [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97]})
    cfg = sl.bootstrap_config({"a": "a"})
    b = _still(sl.bootstrap, d, cfg, method="reset", n=1, params={"p_break": 1}, seed=1, cores=1, progress=False)
    soll = 100 * np.cumprod([1, 0.9925, 0.99, 0.9825, 1.00, 0.9725, 0.98, 0.9925, 0.97])
    np.testing.assert_allclose(np.asarray(b["paths"][0])[:, 0], soll, rtol=1e-13)
    d2 = d.copy(); d2.loc[2, "a"] = 2.5
    with pytest.raises(ValueError, match="Zeile 3 der Spalte 'a' ist >= 2"):
        _still(sl.bootstrap, d2, cfg, method="reset", n=1, progress=False)
    with pytest.raises(ValueError, match="Zeile 4 der Spalte 'a' liegt nicht unter dem doppelten Spaltenmittel"):
        _still(sl.bootstrap, pd.DataFrame({"a": [0.3, 0.3, 0.3, 1.5, 0.3, 0.3]}), cfg, method="reset", n=1,
               progress=False)


def test_evt_kopplung_und_abbruch():
    from statistics import NormalDist
    t = np.arange(1, 401)
    u = ((t * math.sqrt(2)) % 1.0) * 0.98 + 0.01
    a = 1 + 0.02 * np.array([NormalDist().inv_cdf(x) for x in u])
    assert sl.bootstrap_config({"a": "a"})["cross"] == "joint"
    with pytest.raises(Exception, match="nur 3 Werte jenseits der Schwelle"):
        _still(sl.bootstrap, pd.DataFrame({"a": a[:60]}), sl.bootstrap_config({"a": "a"}), method="evt", n=1,
               progress=False)
    d10 = a[:200].copy()
    d10[np.argsort(d10)[:10]] = d10.min() - 0.01
    with pytest.raises(Exception, match="nicht bestimmbar: alle 10 Werte"):
        _still(sl.bootstrap, pd.DataFrame({"a": d10}), sl.bootstrap_config({"a": "a"}), method="evt", n=1,
               progress=False)


def test_standard_auswahl_studie():
    b = _still(sl.bootstrap, pd.DataFrame({"a": 1 + _frac2(200)}), sl.bootstrap_config({"a": "a"}), n=2, seed=1,
               cores=1, progress=False)
    assert b["method"] == "stationary"
    for npath, mp, soll in ((10, 4.0, [1, 3, 6, 8]), (9, 3.0, [1, 4, 7])):
        ix = np.empty(_ext.slc_dep_path_pick(npath, mp, 1, None), dtype=np.int32)
        _ext.slc_dep_path_pick(npath, mp, 1, ix)
        assert ix.tolist() == soll
    assert [_ext.slc_bst_richtung(m, 1) for m in ("sd", "lpm", "taxes", "max_drawdown", "cagr", "sharpe", "skewness",
                                               "eigene")] == [1, 1, 1, 1, 0, 0, 2, 2]
    w0 = rv(33, np.r_[np.zeros(1000), np.ones(1000)], [0, 1000, 1000, 0, 1], 8)
    np.testing.assert_allclose(w0[6:8], [0, 3.841458820694124 / 1003.841458820694], rtol=1e-12, atol=0)
    w5 = rv(33, np.r_[1, 1, 0, 0, np.ones(4)], [0, 4, 4, 0, 1], 8)
    np.testing.assert_allclose(w5[6:8], [0.5 - 0.3499610108478506, 0.5 + 0.3499610108478506], rtol=1e-12)

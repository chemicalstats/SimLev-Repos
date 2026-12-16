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
from simlev import _gmo_lib_models as L_gmo, _boo_lib_models as L_boo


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
                         np.asarray(P, dtype=np.float64).ravel(order="F"), 0, 0, 1, mu, phi, lam, unc, delta, z, stat, pn,
                         np.empty(K * K), np.empty(3))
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
    f = L_gmo.fit_garch11(e, quiet=True)
    assert "konstante Schwankung" in capsys.readouterr().err
    assert f["method"] == "konstant"
    np.testing.assert_allclose([f["mu"], f["omega"], f["persistence"], f["s2_init"]],
                               [e.mean(), e.var(ddof=1), 0, e.var(ddof=1)], rtol=1e-13, atol=0)
    b = _still(sl.bootstrap, pd.DataFrame({"a": np.full(120, 1.0003)}), sl.bootstrap_config({"a": "a"}),
               method="garch", n=1, seed=1, cores=1, progress=False)
    np.testing.assert_allclose(np.asarray(b["paths"][0])[:, 0], 100 * np.cumprod(np.r_[1, np.full(120, 1.0003)]),
                               rtol=1e-13)
    assert f["warn"] == 0 and f["lv_ratio"] == 1.0


def test_garch_warnung_text():
    """Gemeinsame Warnung aus den Merkern des Kerns (seit 1.7.1; Sollwerte und Herleitung in test-bootstrap-modelle.R)."""
    import simlev._boo_bootstrap as B
    from simlev._ipr_pruefen import chk_msg
    assert B._garch_warnung({"warn": 5, "persistence": 0.995, "lv_ratio": 2.5}) == chk_msg(
        "m.prepare_method_info", chk_msg("m.garch_w_pers", 0.995) + "; " + chk_msg("m.garch_w_lang", 2.5))
    assert B._garch_warnung({"warn": 3, "persistence": 1.2, "lv_ratio": math.nan}) == chk_msg(
        "m.prepare_method_info", chk_msg("m.garch_w_instat", 1.2))
    assert B._garch_warnung({"warn": 4, "persistence": 0.9, "lv_ratio": 0.3}) == chk_msg(
        "m.prepare_method_info", chk_msg("m.garch_w_lang", 0.3))
    assert "0.9950 (Warnschwelle 0.99)" in chk_msg("m.garch_w_pers", 0.995) and " 2.5-fach" in chk_msg("m.garch_w_lang", 2.5)


def test_reset_spiegelung():
    # Jeder Pfadtag ist v_t oder 2 mu - v_t (mu = 1,00125); mit p_break = 1 beginnt jeden Tag ein Segment mit eigenem
    # Münzwurf: in 400 Pfaden kommen je Zeile genau diese beiden Werte vor.
    v = [1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97]
    d = pd.DataFrame({"a": v})
    cfg = sl.bootstrap_config({"a": "a"})
    b = _still(sl.bootstrap, d, cfg, method="reset", n=400, params={"p_break": 1}, seed=1, cores=1, progress=False)
    R = np.column_stack([np.asarray(P, dtype=float)[1:, 0] / np.asarray(P, dtype=float)[:-1, 0] for P in b["paths"]])
    for t in range(8):
        assert sorted(set(np.round(R[t], 12))) == sorted([v[t], round(2.0025 - v[t], 12)])
    d2 = d.copy(); d2.loc[2, "a"] = 2.5
    with pytest.raises(ValueError, match="Zeile 3 der Spalte 'a' ist >= 2"):
        _still(sl.bootstrap, d2, cfg, method="reset", n=1, progress=False)
    with pytest.raises(ValueError, match="Zeile 4 der Spalte 'a' liegt nicht unter dem doppelten Spaltenmittel"):
        _still(sl.bootstrap, pd.DataFrame({"a": [0.3, 0.3, 0.3, 1.5, 0.3, 0.3]}), cfg, method="reset", n=1,
               progress=False)


def test_reset_sollwerte():
    # Sollwerte der Spiegelung (wie R tests/methodik/test-bootstrap-modelle.R: 60 Tage, 4000 Pfade, Schranken 5 ZF):
    # jeder Tag mit 1/2 gespiegelt, sichtbarer Wechsel je Tag p/2 unabhängig vom Zustand, Mittel s_t s_t+1 = 1 - p;
    # p_break = 0: Pfad = Daten oder volles Spiegelbild, Pfadmittel = mu.
    n, m = 60, 4000
    v = 1 + 3e-4 + 0.01 * np.sin(1.3 * np.arange(1, n + 1))
    mu = float(np.mean(v))

    def zeichen(p):
        bb = _still(sl.bootstrap, pd.DataFrame({"a": v}), sl.bootstrap_config({"a": "a"}), method="reset", n=m,
                    params={"p_break": p}, seed=7, cores=1, progress=False)
        R = np.column_stack([np.asarray(P, dtype=float)[1:, 0] / np.asarray(P, dtype=float)[:-1, 0] for P in bb["paths"]])
        S = np.where(np.abs(R - v[:, None]) <= 1e-9, 1.0, np.where(np.abs(R - (2 * mu - v[:, None])) <= 1e-9, -1.0, np.nan))
        return R, S

    fenster = [slice(0, 1), slice(1, 10), slice(10, 30), slice(30, 60)]
    for p in (0.05, 0.2):
        _, S = zeichen(p)
        assert not np.isnan(S).any()
        a, z = S[:-1], S[1:]

        def wz(sel):
            w = float(np.mean(a[sel] != z[sel]))
            return abs(w - p / 2) / math.sqrt(p / 2 * (1 - p / 2) / int(np.sum(sel)))

        assert all(abs(float(np.mean(S[f] < 0)) - 0.5) <= 0.04 for f in fenster)
        assert float(np.max(np.abs(S.mean(axis=1)))) <= 0.08
        assert wz(a == a) <= 5 and wz(a > 0) <= 5 and wz(a < 0) <= 5
        assert abs(float(np.mean(a * z)) - (1 - p)) <= 10 * math.sqrt(p / 2 * (1 - p / 2) / a.size)
    R0, S0 = zeichen(0.0)
    assert all((s == s[0]).all() for s in S0.T)
    assert abs(float(np.mean(S0[0] < 0)) - 0.5) <= 0.04
    np.testing.assert_allclose(R0.mean(axis=0), mu, rtol=1e-13)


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
    w0 = np.empty(8)
    x_wprob = np.ascontiguousarray(np.asarray(np.r_[np.zeros(1000), np.ones(1000)], dtype=np.float64).ravel())
    _ext.boo_wprob(x_wprob, 1000.0, 1000.0, 0.0, 1.0, w0)
    np.testing.assert_allclose(w0[6:8], [0, 3.841458820694124 / 1003.841458820694], rtol=1e-12, atol=0)
    w5 = np.empty(8)
    x_wprob = np.ascontiguousarray(np.asarray(np.r_[1, 1, 0, 0, np.ones(4)], dtype=np.float64).ravel())
    _ext.boo_wprob(x_wprob, 4.0, 4.0, 0.0, 1.0, w5)
    np.testing.assert_allclose(w5[6:8], [0.5 - 0.3499610108478506, 0.5 + 0.3499610108478506], rtol=1e-12)


def test_ms_start_mittel_hoch():
    # seit 1.7.1 (Sollwerte und Herleitung in tests/methodik/test-bootstrap-modelle.R): sum pi_k mu_k = Stichprobenmittel,
    # Kennzahlen, Merker hoch des Pfads genau über dem 4-Fachen von vref
    n = 300
    t = np.arange(1, n + 1)
    y = 0.01 * np.sin(t * 0.7) * (1 + (t > 150)) + 2e-4
    reg = np.ascontiguousarray((1 + (t > 150)).astype(np.int32))
    f = lambda v: np.ascontiguousarray(np.asarray(v, dtype=np.float64))   # noqa: E731
    K = 2
    mu, phi, lam, unc, stat = (np.empty(K) for _ in range(5))
    delta, z, pn, h0, kenn = np.empty(K * K), np.empty(n), np.empty(K, dtype=np.int64), np.empty(K * K), np.empty(3)
    P = np.array([[0.97, 0.03], [0.05, 0.95]])
    _ext.slc_bst_ms_info(f(y), reg, f(np.full(n, 1e-4)), f([2e-6, 1e-5]), f([0.05, 0.1]), f([0.9, 0.8]), f([0.04, 0.08]),
                         P.ravel(order="F"), 0, 0, 1, mu, phi, lam, unc, delta, z, stat, pn, h0, kenn)
    assert abs(float(stat @ mu) - float(np.mean(y))) <= 1e-14 * abs(float(np.mean(y)))
    d = h0[[0, 3]]
    np.testing.assert_allclose(kenn[:2], [np.var(y, ddof=1), np.sqrt(d.max() / d.min())], rtol=1e-12)

    def gen(vref):
        s = sl._gzu_lib.main_stream(3)
        return L_boo.boot_ms_garch(20, 0, 1, 2, [0, 0], [0, 0], [0, 0], [1, 1], [0, 0], [0, 0], [0, 0], np.eye(2),
                               np.zeros((2, 2)), [1, 1], [1, 0], [np.arange(1, 3), np.arange(1, 3)], [-1.0, 1.0], [], [], [],
                               [], [], [], [], np.zeros((0, 0)), h_start=np.full((2, 2), 4e-4), vref=vref, stream=s)
    assert gen(1e-4 * (1 - 1e-9))["hoch"] is True
    assert gen(1e-4 * (1 + 1e-9))["hoch"] is False


def test_garch_drift_stichprobenmittel():
    # Drift wählbar (Sollwert wie in tests/methodik/test-bootstrap-modelle.R): garch_drift = "sample" setzt mu auf das
    # Stichprobenmittel, der Standard bleibt der Modellwert
    from simlev import _boo_bootstrap as B
    t = np.arange(1, 601)
    e = 3e-4 + 0.01 * np.sin(0.7 * t) * (1 + 0.5 * np.cos(0.05 * t))
    ret = (1 + e).reshape(-1, 1)
    cfg = sl.bootstrap_config({"a": "a"})
    im = _still(B._prepare_method_info, ret, cfg, "garch", {})
    is_ = _still(B._prepare_method_info, ret, cfg, "garch", {"garch_drift": "sample"})
    assert abs(is_["garch"]["mu"] - float(np.sum(e)) / e.size) <= 1e-14
    assert im["garch"]["mu"] != is_["garch"]["mu"]

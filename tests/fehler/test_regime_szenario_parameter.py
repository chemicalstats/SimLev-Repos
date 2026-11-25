"""Regime, Szenarien, Signalanalyse und Parametersuche in Python: Mindestzahl und Vergleich ohne Regime, Prüfung je
Annahme im Entropy Pooling, Hansen-Hodrick-Gewichte und tatsächlicher Polynomgrad, Gleichstand nach dem eigenen Wert,
gleichmäßige ganzzahlige Ziehung, gewichtetes Plateau, NA von param_range (Gegenstück zu
tests/methodik/test-regime-szenario-parameter.R; Sollwerte und Herleitungen dort)."""
import contextlib
import copy
import io
import math
import warnings

import numpy as np
import pandas as pd
from scipy import stats

import simlev as sl
from simlev import param_search as _ps


def _mit(f, *a, **k):
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        r = f(*a, **k)
    return r, err.getvalue(), " ".join(str(x.message) for x in w)


def _tage(n):
    return pd.date_range("2012-01-02", periods=n, freq="D")


def test_hmm_mindestzahl_und_ein_zustand():
    rng = np.random.default_rng(3)
    R = rng.normal(0, 0.01, (141, 14))
    P = 100 * np.exp(np.vstack([np.zeros(14), np.cumsum(R, axis=0)]))
    d0 = pd.DataFrame(P, columns=[f"x{j}" for j in range(14)])
    d0.insert(0, "date", _tage(142))
    cols = [f"x{j}" for j in range(14)]
    try:
        sl.regime_hmm(d0.iloc[:140], cols, k=2, frequency="day")
        raise AssertionError("kein Abbruch")
    except ValueError as e:
        assert "mindestens 140" in str(e)
    h, _, w = _mit(sl.regime_hmm, d0, cols, k=2, frequency="day", n_start=1)
    assert h["filtered"].shape[0] == 141 and "241 Parameter" in w
    # loglik_1, bic_1 von Hand (bivariate Normalverteilung mit Ridge)
    T = 400
    R = np.column_stack([rng.normal(3e-4, 0.01, T), rng.normal(1e-4, 0.02, T)])
    P = 100 * np.exp(np.vstack([np.zeros(2), np.cumsum(R, axis=0)]))
    d = pd.DataFrame({"date": _tage(T + 1), "a": P[:, 0], "b": P[:, 1]})
    h, err, _ = _mit(sl.regime_hmm, d, ["a", "b"], k=2, frequency="day")
    X = np.diff(np.log(P), axis=0)
    Xc = X - X.mean(axis=0)
    S = Xc.T @ Xc / T + np.diag(np.full(2, 1e-10 + 1e-6 * X.var(axis=0, ddof=1).mean()))
    q = np.einsum("ij,jk,ik->i", Xc, np.linalg.inv(S), Xc)
    ll = float(np.sum(-0.5 * (2 * math.log(2 * math.pi) + math.log(np.linalg.det(S)) + q)))
    assert math.isclose(h["loglik_1"], ll, rel_tol=1e-9)
    assert math.isclose(h["bic_1"], -2 * ll + 5 * math.log(T), rel_tol=1e-9)
    assert h["bic_1"] < h["bic"] and "ein Modell ohne Regime" in err
    assert "Ohne Regime (ein Zustand)" in str(h)


def test_hmm_converged_im_letzten_schritt():
    rng = np.random.default_rng(5)
    v = np.resize(np.repeat([0.006, 0.02], 100), 600)
    d = pd.DataFrame({"date": _tage(601), "a": 100 * np.exp(np.cumsum(np.r_[0, rng.normal(0, v)]))})
    h, _, _ = _mit(sl.regime_hmm, d, "a", k=2, frequency="day", n_start=1)
    it = h["iterations"]
    r, _, w = _mit(sl.regime_hmm, d, "a", k=2, frequency="day", n_start=1, max_iter=it)
    assert r["converged"] and r["iterations"] == it and "Iterationsgrenze" not in w
    r, _, w = _mit(sl.regime_hmm, d, "a", k=2, frequency="day", n_start=1, max_iter=it - 1)
    assert not r["converged"] and "Iterationsgrenze" in w


def test_entropy_pooling_je_annahme():
    rng = np.random.default_rng(2)
    n = 400
    s = pd.DataFrame({"A": np.r_[0.05, rng.uniform(-0.05, 0.049, n - 1)], "N": rng.normal(1000, 50, n)})
    ep, _, w = _mit(sl.scenario_entropy_pooling, s, ["A"], [sl.view_mean("A", 0.08), sl.view_mean("N", 1e6, op="<=")],
                    states=["N"])
    assert "1 Bedingung(en)" in w and "effective_n" in w and ep["effective_n"] < 2
    ep, _, w = _mit(sl.scenario_entropy_pooling, s, ["A"], [sl.view_mean("A", 0.01), sl.view_mean("N", 1e6, op="<=")],
                    states=["N"])
    assert w == "" and math.isclose(float(np.sum(np.asarray(ep["prob"]) * s["A"])), 0.01, rel_tol=1e-6)


def _hh(z, pos, L):
    return float(np.sum(np.outer(z, z) * (np.abs(np.subtract.outer(pos, pos)) <= L)))


def test_signal_hansen_hodrick_und_welch():
    rng = np.random.default_rng(7)
    n = 160
    d = pd.DataFrame({"date": pd.date_range("2018-01-01", periods=n)})
    d["p"] = 100 * np.cumprod(1 + rng.normal(5e-4, 0.01, n))
    d["s"] = rng.standard_normal(n)
    sa = sl.signal_analysis(d, "s", "p", horizon=6, step=2, bins=3, degree=0)
    assert sa["test"] == "hansen_hodrick"
    f = sa["data"]["forward"].to_numpy()
    b = sa["data"]["bin"].cat.codes.to_numpy() + 1
    pos = np.arange(len(f), dtype=float)
    for j in (1, 2, 3):
        e = f[b == j] - f[b == j].mean()
        v = _hh(e, pos[b == j], 2) / (b == j).sum() ** 2
        assert math.isclose(sa["bins"]["se"].iloc[j - 1], math.sqrt(v), rel_tol=1e-12)
    z = np.zeros(len(f))
    z[b == 3] = (f[b == 3] - f[b == 3].mean()) / (b == 3).sum()
    z[b == 1] = -(f[b == 1] - f[b == 1].mean()) / (b == 1).sum()
    tt = (f[b == 3].mean() - f[b == 1].mean()) / math.sqrt(_hh(z, pos, 2))
    assert math.isclose(sa["spread"]["t"], tt, rel_tol=1e-12)
    assert math.isclose(sa["spread"]["p"], 2 * stats.norm.cdf(-abs(tt)), rel_tol=1e-12)
    assert "t nach Hansen-Hodrick" in str(sa)
    sw = sl.signal_analysis(d, "s", "p", horizon=6, bins=3, degree=0)
    f = sw["data"]["forward"].to_numpy()
    b = sw["data"]["bin"].cat.codes.to_numpy() + 1
    tw = stats.ttest_ind(f[b == 3], f[b == 1], equal_var=False)
    assert sw["test"] == "welch" and math.isclose(sw["spread"]["t"], tw.statistic, rel_tol=1e-12)


def test_signal_rueckfall_und_polygrad():
    n, a, c = 64, 0.02, -0.01
    P = np.zeros(n + 2)
    P[:2] = (100, 101)
    for t in range(n):
        P[t + 2] = P[t] * (1 + (a if t % 2 == 0 else c))
    rng = np.random.default_rng(1)
    d = pd.DataFrame({"date": pd.date_range("2019-01-01", periods=n + 2), "p": P, "s": rng.standard_normal(n + 2)})
    sa = sl.signal_analysis(d, "s", "p", horizon=2, step=1, bins=2, degree=0)
    f = sa["data"]["forward"].to_numpy()
    u, nn = (a - c) / 2, len(f)
    vb = (nn * u ** 2 - (nn - 1) * u ** 2) / nn ** 2
    assert math.isclose(sa["overall"]["t"], f.mean() / math.sqrt(vb), rel_tol=1e-9)
    rng = np.random.default_rng(9)
    m = 240
    d = pd.DataFrame({"date": pd.date_range("2016-01-01", periods=m)})
    d["p"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, m))
    d["s"] = np.resize([1, 2, 3, 4, 4 + 1e-10, 4 + 2e-10], m)
    sa, _, w = _mit(sl.signal_analysis, d, "s", "p", horizon=5, bins=3, degree=4)
    assert "Grad 4 ist nicht vollst" in w and sa["fit"]["model"]["degree"] == 3


def _st():
    return sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="signal", signal_buy="buy",
                                                signal_sell="sell"))


def _daten(n, seed):
    rng = np.random.default_rng(seed)
    d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
    d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.011, n))
    return d


def _b(st):
    return lambda p: {"strategy": st, "signal": lambda df: sl.signal_sma(df["A"], n=int(p["n"]), band=p["band"])}


def test_plateau_gleichstand_und_gewichtet():
    st = _st()
    ps, _, _ = _mit(sl.param_search, _daten(300, 1), _b(st), sl.param_space(n=[10, 30], band=[0, 1]), burn_in=40)
    obj = ps["objective"]
    for v in ([0.1, 0.9, 0.3, 0.2], [0.5, 0.5, np.inf, 0.5]):
        res = ps["results"].copy()
        res[obj] = np.asarray(v, dtype=float)
        q = copy.copy(ps)
        q["results"] = res
        assert int(q.summary()["best_plateau"]["id"].iloc[0]) == int(res["id"].iloc[int(np.argmax(v))])
    ps, _, _ = _mit(sl.param_search, _daten(500, 2), _b(st), sl.param_space(n=[10, 20, 40], band=[0, 0.5, 1]),
                    burn_in=50)
    r = ps["results"]
    li = np.column_stack([pd.Index([10, 20, 40]).get_indexer(r["n"]), pd.Index([0, 0.5, 1]).get_indexer(r["band"])])
    nb = [np.flatnonzero((np.abs(li[:, 0] - li[i, 0]) <= 1) & (np.abs(li[:, 1] - li[i, 1]) <= 1)) for i in range(len(r))]
    v = r[obj].to_numpy(dtype=float)
    pm = np.array([v[j].mean() for j in nb])
    cnt = np.array([len(j) for j in nb], dtype=float)
    pw = sl.param_plateau(ps, weighted=True)["plateau_mean"].to_numpy()
    assert np.allclose(pw, v.mean() + np.sqrt(cnt / cnt.max()) * (pm - v.mean()), rtol=1e-14, atol=0)
    sd = r["sd"].to_numpy(dtype=float)
    assert np.array_equal(sl.param_plateau(ps, metric="sd")["plateau_min"].to_numpy(), [sd[j].max() for j in nb])


def test_ganzzahlig_gleichmaessig_und_na():
    u = (np.arange(10000) + 0.5) / 10000
    z = _ps._ps_map(sl.param_range(1, 5, integer=True), u)
    assert np.array_equal(np.bincount(z.astype(int))[1:], np.full(5, 2000))
    N = 100000
    u = (np.arange(N) + 0.5) / N
    z = _ps._ps_map(sl.param_range(1, 10, integer=True, log=True), u)
    soll = N * np.log((np.arange(1, 11) + 0.5) / (np.arange(1, 11) - 0.5)) / math.log(21)
    assert np.all(np.abs(np.bincount(z.astype(int), minlength=11)[1:] - soll) <= 1)
    assert sl.param_range(1, 5, n=2.7, step=1)["n"] is pd.NA

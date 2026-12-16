"""Abhängigkeit in Python: Teiler der Randabhängigkeit, p-Wert und gültige Wiederholungen des Regimevergleichs,
Vergleich der DCC mit konstanter Korrelation, Randhinweise für den zweiten Copula-Parameter, Güte der Vine-Kanten an
den gezeigten Parametern, Bootstrap-Intervalle von tail_covar und früher Abbruch unerfüllbarer Stress-Bänder
(Gegenstück zu tests/methodik/test-abhaengigkeit.R; Sollwerte und Herleitungen dort)."""
import contextlib
import io
import math
import warnings

import numpy as np
import pandas as pd
import pytest
from scipy import special, stats

import simlev as sl


def _mit(f, *a, **k):
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        r = f(*a, **k)
    return r, err.getvalue(), " ".join(str(x.message) for x in w)


def test_tail_vollstaendig_und_hand():
    rng = np.random.default_rng(1)
    for n in (100, 333, 997):
        x = rng.normal(size=n)
        q = [v for v in (0.01, 0.03, 0.05, 0.07, 0.1, 0.2) if v * (n + 1) >= 1]
        t = sl.tail_dependence(x, x, q=q)
        assert list(t["lower"]) == [1.0] * len(q) and list(t["upper"]) == [1.0] * len(q)
    t = sl.tail_dependence(np.arange(1.0, 11.0), np.array([3.0, 1, 2, 4, 5, 6, 7, 8, 9, 10]), q=[0.25])
    assert float(t["lower"].iloc[0]) == 0.5 and float(t["upper"].iloc[0]) == 1.0
    t = sl.tail_dependence(rng.normal(size=50), rng.normal(size=50), q=[0.01, 0.1])
    assert math.isnan(float(t["lower"].iloc[0])) and math.isnan(float(t["upper"].iloc[0]))
    assert int(t["n_lower"].iloc[0]) == 0 and np.isfinite(float(t["lower"].iloc[1]))


def _regime(n, hoch, tief, seed):
    rng = np.random.default_rng(seed)
    d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
    infl = 2 + np.cumsum(rng.normal(0, 0.05, n))
    e1, e2 = rng.normal(size=n), rng.normal(size=n)
    rho = np.where(infl > np.median(infl), hoch, tief)
    d["stocks"] = 100 * np.exp(np.cumsum(0.01 * e1))
    d["bonds"] = 100 * np.exp(np.cumsum(0.005 * (rho * e1 + np.sqrt(1 - rho ** 2) * e2)))
    d["inflation"] = infl
    return d


def test_p_zuschlag():
    d = _regime(1500, 0.9, -0.3, 1)
    for B in (19, 49):
        da, _, _ = _mit(sl.dependence_analysis, d, ["stocks", "bonds"], conditions="inflation", B=B, seed=1, dcc=False,
                        copulas=False, frequency="day", n_regimes=2)
        df = da["differences"]
        assert float(df["p_pearson"].iloc[0]) == 2 / (B + 1)
        assert float(df["p_spearman"].iloc[0]) == 2 / (B + 1)
        assert int(df["n_boot"].iloc[0]) == B


def test_wenige_gueltige():
    rng = np.random.default_rng(5)
    n = 61
    d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n),
                      "stocks": 100 * np.exp(np.cumsum(rng.normal(0, 0.01, n))),
                      "bonds": 100 * np.exp(np.cumsum(rng.normal(0, 0.01, n))),
                      "state": [0.0] * 50 + [1.0] * 11})
    seen = set()
    for s in range(1, 9):
        da, _, w = _mit(sl.dependence_analysis, d, ["stocks", "bonds"], conditions="state", B=99, seed=s, dcc=False,
                        copulas=False, frequency="day", breaks={"state": [-np.inf, 0.5, np.inf]})
        df = da["differences"]
        nb = int(df["n_boot"].iloc[0])
        wenige = nb < 99 / 2
        seen.add(wenige)
        assert math.isnan(float(df["p_pearson"].iloc[0])) == wenige
        assert ("Bootstrap-Wiederholungen gültig" in w) == wenige
        assert np.isfinite(float(df["diff_pearson"].iloc[0]))
    assert seen == {True, False}


def test_dcc_test_hand():
    rng = np.random.default_rng(1)
    n = 600
    e = rng.normal(size=(n, 2))
    rt = 0.5 + 0.3 * np.sin(np.arange(1, n + 1) / 40)
    R = np.column_stack([0.01 * e[:, 0], 0.01 * (rt * e[:, 0] + np.sqrt(1 - rt ** 2) * e[:, 1])])
    fit, _, _ = _mit(sl.dependence_dcc, R)
    z = np.asarray(fit["z"], dtype=float)
    rho = float(np.corrcoef(z[:, 0], z[:, 1])[0, 1])
    l0 = -0.5 * np.sum(np.log(1 - rho ** 2) + (z[:, 0] ** 2 - 2 * rho * z[:, 0] * z[:, 1] + z[:, 1] ** 2) / (1 - rho ** 2)
                       - z[:, 0] ** 2 - z[:, 1] ** 2)
    assert fit["loglik_const"] == pytest.approx(l0, rel=1e-10)
    assert fit["lr_stat"] == pytest.approx(2 * (fit["loglik"] - l0), rel=1e-9, abs=1e-12)
    assert fit["p_value"] == pytest.approx(stats.chi2.sf(fit["lr_stat"], 2), rel=1e-10)


def test_copula_rand_zweiter_parameter():
    rng = np.random.default_rng(3)
    n = 1000
    z = rng.normal(size=(n, 2)) @ np.linalg.cholesky(np.array([[1, 0.5], [0.5, 1]])).T
    w = np.sqrt(rng.chisquare(1, n))
    r, err, _ = _mit(sl.copula_fit, z[:, 0] / w, z[:, 1] / w, families=["t", "gaussian"])
    assert float(r.loc[r["family"] == "t", "par2"].iloc[0]) == pytest.approx(2, abs=1e-12)
    assert "zweite Parameter der Familie 't' liegt am Rand des Suchbereichs (2, Grenze 2)" in err
    a = rng.normal(size=500)
    r, err, _ = _mit(sl.copula_fit, a, 0.5 * a + rng.normal(size=500), families=["t", "tawn1"])
    assert "zweite Parameter" not in err


def test_vine_t_kante_500():
    # Daten wie im R-Test sind nicht dieselben (anderer Zufallsgenerator): einen Datensatz mit nu > 500 suchen
    for s in range(1, 30):
        rng = np.random.default_rng(s)
        n = 400
        X = rng.normal(size=(n, 2)) @ np.linalg.cholesky(np.array([[1, 0.6], [0.6, 1]])).T
        fit, _, _ = _mit(sl.copula_vine_fit, pd.DataFrame(X, columns=["A", "B"]), families=["t"])
        p = fit["pairs"]
        if float(p["par2"].iloc[0]) == 500:
            break
    else:
        pytest.fail("kein Datensatz mit nu > 500")
    nu, rho = 500.0, float(p["par1"].iloc[0])
    u = stats.rankdata(X[:, 0]) / (n + 1)
    v = stats.rankdata(X[:, 1]) / (n + 1)
    x, y = stats.t.ppf(u, nu), stats.t.ppf(v, nu)
    lc = (special.gammaln((nu + 2) / 2) + special.gammaln(nu / 2) - 2 * special.gammaln((nu + 1) / 2)
          - np.log(1 - rho ** 2) / 2 - (nu + 2) / 2 * np.log1p((x ** 2 - 2 * rho * x * y + y ** 2) / (nu * (1 - rho ** 2)))
          + (nu + 1) / 2 * (np.log1p(x ** 2 / nu) + np.log1p(y ** 2 / nu)))
    assert float(p["loglik"].iloc[0]) == pytest.approx(float(np.sum(lc)), rel=1e-9)
    assert float(p["aic"].iloc[0]) == pytest.approx(4 - 2 * float(np.sum(lc)), rel=1e-9)


def _covar(n, seed):
    rng = np.random.default_rng(seed)
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
    e = rng.normal(size=n)
    d["aktien"] = 100 * np.cumprod(1 + 0.01 * e)
    d["anleihen"] = 100 * np.cumprod(1 + 0.004 * (0.3 * e + rng.normal(size=n)))
    d["portfolio"] = 0.6 * d["aktien"] + 0.4 * d["anleihen"]
    return d


def test_tail_covar_bootstrap():
    d = _covar(3 * 365, 1)
    a0 = sl.tail_covar(d, "portfolio", ["aktien", "anleihen"], q=0.05)
    assert "beta_se" not in a0["summary"].columns and "B" not in a0
    b = sl.tail_covar(d, "portfolio", ["aktien", "anleihen"], q=0.05, B=49, seed=1)
    s = b["summary"]
    pd.testing.assert_frame_equal(s[list(a0["summary"].columns)], a0["summary"])
    assert (s["beta_lower"] <= s["beta_upper"]).all() and (s["delta_covar_lower"] <= s["delta_covar_upper"]).all()
    assert list(s["B_failed"]) == [0, 0] and b["B"] == 49
    s2 = sl.tail_covar(d, "portfolio", ["aktien", "anleihen"], q=0.05, B=49, seed=1)["summary"]
    pd.testing.assert_frame_equal(s, s2)
    assert "90%-KI" in str(b)


def test_stress_frueher_abbruch():
    rng = np.random.default_rng(1)
    n = 500
    C = np.full((3, 3), 0.9) + 0.1 * np.eye(3)
    z = rng.normal(size=(n, 3)) @ np.linalg.cholesky(C).T
    d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n, freq="7D"),
                      "A": 100 * np.exp(np.cumsum(0.02 * z[:, 0])), "B": 100 * np.exp(np.cumsum(0.02 * z[:, 1])),
                      "C": 100 * np.exp(np.cumsum(0.02 * z[:, 2]))})
    st = {"A": [0, 0.001], "B": [0.999, 1], "C": [0, 0.001]}
    with pytest.raises(Exception, match=r"bei 1e\+05 Ziehungen"):
        _mit(sl.scenario_copula, d, ["A", "B", "C"], family="gaussian", stress=st, seed=1)
    with pytest.raises(Exception, match=r"bei 4e\+04 Ziehungen"):
        _mit(sl.scenario_copula, d, ["A", "B", "C"], families=["gaussian"], stress=st, seed=1)


# Copula-Standard seit 1.7.1 (Gegenstück zu tests/methodik/test-abhaengigkeit.R; Sollwerte aus der Definition)
def _cop_daten():
    i = np.arange(1, 301, dtype=np.float64)
    return (i * 0.6180339887498949) % 1.0, (i * i * 0.7548776662466927 + 0.3) % 1.0, (i * 0.41421356237 + 0.1) % 1.0


def test_copula_standard_bic_aic():
    a, b, w = _cop_daten()
    y = 0.15 * a + w
    f = _mit(sl.copula_fit, a, b)[0]
    fa = _mit(sl.copula_fit, a, b, criterion="aic")[0]
    fb = _mit(sl.copula_fit, a, b, criterion="bic")[0]
    assert f.attrs["tau"] < 0 and fb["bic"].min() >= 0
    assert fa["family"][0] == "clayton_270" and fa["aic"][0] < 0
    assert f["family"][0] == "independence" and np.isnan(f["par1"][0]) and np.isnan(f["par2"][0])
    assert [f[k][0] for k in ("loglik", "aic", "bic", "lambda_lower", "lambda_upper")] == [0.0] * 5
    pd.testing.assert_frame_equal(f.iloc[1:].reset_index(drop=True), fa, check_exact=True)
    g = _mit(sl.copula_fit, a, y)[0]
    pd.testing.assert_frame_equal(g, _mit(sl.copula_fit, a, y, criterion="aic")[0], check_exact=True)
    assert g["family"][0] == "gaussian" and _mit(sl.copula_fit, a, y, criterion="bic")[0]["bic"].min() < 0
    pd.testing.assert_frame_equal(_mit(sl.copula_fit, a, b, families="all")[0], f, check_exact=True)
    f6n = ["gaussian", "t", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "frank", "joe_90", "joe_270"]
    pd.testing.assert_frame_equal(sl.copula_fit(a, b, families=f6n), fa, check_exact=True)
    pd.testing.assert_frame_equal(sl.copula_fit(a, b, families=f6n, criterion="bic_aic"), f, check_exact=True)
    with pytest.raises(ValueError, match="criterion"):
        sl.copula_fit(a, b, criterion="aicc")
    X = pd.DataFrame({"a": a, "b": b})
    v = _mit(sl.copula_vine_fit, X)[0]
    assert v["criterion"] == "bic_aic" and list(v["pairs"]["family"]) == ["independence"]
    assert list(_mit(sl.copula_vine_fit, X, criterion="aic")[0]["pairs"]["family"]) == ["clayton_270"]
    vy = _mit(sl.copula_vine_fit, pd.DataFrame({"a": a, "y": y}))[0]
    assert list(vy["pairs"]["family"]) == ["gaussian"] and vy["pairs"]["aic"][0] == g["aic"][0]
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        print(v)
    assert "Kriterium AIC, Unabhängigkeit nach BIC" in buf.getvalue()
    s = _mit(sl.scenario_copula, X, ["a", "b"], n=200, families="all", seed=1)[0]
    assert s["copula"]["family"] == "independence"


def test_copula_experimentell(monkeypatch):
    from simlev import _pz_ipr
    a, b, _ = _cop_daten()
    X = pd.DataFrame({"a": a, "b": b})
    monkeypatch.delenv("SIMLEV_EXPERIMENTAL", raising=False)
    _pz_ipr._experimentell_neu()
    try:
        assert _mit(sl.copula_fit, a, b, families="all")[1] == ""
        assert not any(("galambos" in f or "tawn" in f) for f in sl.copula_fit(a, b)["family"])
        assert "copula_fit(families: galambos, tawn1, tawn2) ist experimentell" in \
            _mit(sl.copula_fit, a, b, families=["gaussian", "galambos_90"])[1]
        assert _mit(sl.copula_fit, a, b, families=["tawn2_270"])[1] == ""
        assert "copula_vine_fit(families: galambos, tawn1, tawn2) ist experimentell" in \
            _mit(sl.copula_vine_fit, X, families=["gumbel", "tawn1"])[1]
        assert "scenario_copula(families: galambos, tawn1, tawn2) ist experimentell" in \
            _mit(sl.scenario_copula, X, ["a", "b"], n=50, families="galambos", seed=1)[1]
        _pz_ipr._experimentell_neu()
        monkeypatch.setenv("SIMLEV_EXPERIMENTAL", "0")
        assert _mit(sl.copula_fit, a, b, families="galambos")[1] == ""
    finally:
        _pz_ipr._experimentell_neu()

"""Sharpe-Tests in entarteten Fällen, max_sharpe ohne Überrendite, Verzögerung der Signale, Zielvolatilität für das
Depot, Canary-Anlagen ohne Score und Rebalancing-Auslöser in Python (Gegenstück zu tests/methodik/test-signale-taktik.R;
Sollwerte und Herleitungen dort)."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl


def _mit(f, *a, **k):
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        r = f(*a, **k)
    return r, err.getvalue(), " ".join(str(x.message) for x in w)


_X = np.random.default_rng(5309).normal(4e-4, 0.01, 260)


def test_sharpe_test_proportional():
    for c in (2.0, 0.5, 0.37, 7.3):
        r, m, _ = _mit(sl.sharpe_test, _X, c * _X, frequency="day")
        assert list(r[["difference", "se", "z", "p_value"]]) == [0.0, 0.0, 0.0, 1.0]
        assert m.count("proportional") == 1
    r, m, _ = _mit(sl.sharpe_test, _X, _X, frequency="day")
    assert r["p_value"] == 1.0 and m == ""
    r, m, _ = _mit(sl.sharpe_test, _X, -2 * _X, frequency="day")
    assert r["p_value"] < 1 and r["se"] > 0 and m == ""


def test_sharpe_test_einheitenfrei():
    # wie tests/methodik/test-signale-taktik.R: Ergebnis unabhängig von der Maßeinheit, auch mit kernel="qs" und prewhiten
    e = np.random.default_rng(77).standard_normal((250, 2))
    a = 0.1 + e[:, 0]
    b = 0.1 + 0.5 * e[:, 0] + np.sqrt(0.75) * e[:, 1]
    ver = ({}, {"prewhiten": True}, {"kernel": "qs"}, {"kernel": "qs", "prewhiten": True},
           {"method": "bootstrap", "B": 99, "seed": 1})
    f = ["sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high"]
    for v in ver:
        r1 = sl.sharpe_test(a, b, ppy=52, **v)[f].to_numpy(dtype=float)
        for x, y in [(c * a, c * b) for c in (2.0 ** -30, 2.0 ** -6, 2.0 ** 6, 2.0 ** 20)] + [(2.0 ** -6 * a, b), (a, 0.01 * b)]:
            r = sl.sharpe_test(x, y, ppy=52, **v)[f].to_numpy(dtype=float)
            assert r == pytest.approx(r1, rel=1e-9, abs=1e-12), v


def test_sharpe_deflated_eine_spalte():
    R = _X.reshape(-1, 1)
    d, _, w = _mit(sl.sharpe_deflated, R, frequency="day", n_trials=100)
    assert d["var_sr"] == pytest.approx(252 / 259, rel=1e-12)
    assert d["sr0"] == pytest.approx((252 / 259) ** 0.5 * 2.50759, rel=2e-6)
    assert "T = 260" in w
    assert d["dsr"] == pytest.approx(float(sl.sharpe_probabilistic(_X, benchmark=d["sr0"], ppy=252)), rel=1e-12)
    d, _, w = _mit(sl.sharpe_deflated, R, frequency="day", n_trials=10, var_sr=0.04)
    assert d["sr0"] == pytest.approx(0.2 * 1.53875, rel=2e-6) and w == ""
    with pytest.raises(ValueError, match="var_sr"):
        sl.sharpe_deflated(R, frequency="day", var_sr=-1)



def test_sharpe_deflated_standard_und_experimentell(monkeypatch):
    from simlev import _pz_ipr
    rng = np.random.default_rng(77)
    f = rng.normal(0, 0.01, 300)
    R = np.column_stack([f + rng.normal(1e-4 * k, 0.01, 300) for k in range(1, 7)])
    monkeypatch.delenv("SIMLEV_EXPERIMENTAL", raising=False)
    _pz_ipr._experimentell_neu()
    try:
        a, err, _ = _mit(sl.sharpe_deflated, R, frequency="day")
        assert a["n_trials"] == 6 and err == ""
        b, err, _ = _mit(sl.sharpe_deflated, R, frequency="day", effective=True)
        assert b["n_trials"] == pytest.approx(b["rho"] + (1 - b["rho"]) * 6, rel=1e-14)
        assert b["n_trials"] < 6 and b["sr0"] < a["sr0"]
        assert "sharpe_deflated(effective) ist experimentell" in err
        assert _mit(sl.sharpe_deflated, R, frequency="day", effective=True)[1] == ""
        _pz_ipr._experimentell_neu()
        assert _mit(sl.sharpe_deflated, R, frequency="day", effective=True, n_trials=4)[1] == ""
        monkeypatch.setenv("SIMLEV_EXPERIMENTAL", "0")
        assert _mit(sl.sharpe_deflated, R, frequency="day", effective=True)[1] == ""
    finally:
        _pz_ipr._experimentell_neu()


def test_max_sharpe_ohne_ueberrendite():
    u = np.tile([1.0, -1, 1, -1], 26)
    v = np.tile([1.0, 1, -1, -1], 26)
    R = pd.DataFrame({"a": 2e-4 + 0.01 * u, "b": 1e-4 + 0.02 * v})
    o, _, w = _mit(sl.portfolio_optimize, R, method="max_sharpe", risk_free=50)
    assert np.allclose(np.asarray(o["weights"], dtype=float), [0.8, 0.2], rtol=0, atol=1e-8)
    assert "Minimum-Varianz" in w
    o, _, w = _mit(sl.portfolio_optimize, R, method="max_sharpe", risk_free=0)
    assert np.allclose(np.asarray(o["weights"], dtype=float), [8 / 9, 1 / 9], rtol=0, atol=1e-8)
    assert "Minimum-Varianz" not in w


def test_lag_hinweis():
    k = 100 * np.cumprod(1 + np.random.default_rng(3).normal(3e-4, 0.01, 400))
    a, m0, _ = _mit(sl.signal_sma, k, n=50)
    b, m1, _ = _mit(sl.signal_sma, k, n=50, lag=1)
    assert m0.count("lag = 0") == 1 and m1 == ""
    assert list(np.asarray(b["buy"], dtype=bool)) == [False] + list(np.asarray(a["buy"], dtype=bool)[:-1])


def test_zielvolatilitaet_depot_und_canary():
    rng = np.random.default_rng(11)
    n = 4 * 365
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n).date})
    d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.012, n))
    d["geld"] = 100 * np.cumprod(np.full(n, 1 + 0.01 / 365))
    a, m, _ = _mit(sl.tactical_target_volatility, d, {"aktien": 0.6, "geld": 0.4}, "geld", target=8)
    b, mb, _ = _mit(sl.tactical_target_volatility, d, {"aktien": 0.6, "geld": 0.4}, "geld", target=8, scope="portfolio")
    e = np.asarray(a.attrs["exposure"])
    assert "sichere Anlage 'geld'" in m and mb == ""
    assert np.allclose(b["aktien"], e, rtol=1e-14, atol=0) and np.allclose(a["aktien"], 0.6 * e, rtol=1e-14, atol=0)
    d["can"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
    d.loc[pd.to_datetime(d["date"]) < pd.Timestamp("2015-07-01"), "can"] = np.nan
    _, _, w = _mit(sl.tactical_rotation, d, ["aktien"], safe=["geld"], canary=["can"], lookbacks=[1])
    assert "an 6 von" in w and "erster solcher Termin 2015-02-28" in w
    d["leer"] = np.nan
    with pytest.raises(ValueError, match="'leer' ohne Kurs"):
        sl.tactical_rotation(d, ["aktien"], safe=["geld"], canary=["leer"])


def test_rebalance_trigger_regel():
    t = lambda *a, **k: sl.rebalance_trigger(*a, **k)["rebal_trigger"].tolist()  # noqa: E731
    assert t(pd.DataFrame({"target_leverage": [1, 1, 0, 0, 0, 1.5]}), "rel_leverage", threshold=10) == \
        [False, False, True, False, False, True]
    assert t(pd.DataFrame({"target_leverage": [0, 0, 1, 1.05]}), "rel_leverage", threshold=10) == [False, False, True, False]
    assert t(pd.DataFrame({"sigma_ewma": [0.1, 0.1, 0, 0, 0.12, 0.13]}), "vol_band", threshold=20) == \
        [False, False, True, False, True, False]
    h = pd.DataFrame({"h": [1, 1.07, 1.14, 1.2, 1.3, 1.31]})
    assert t(h, "combined", lev_col="h", triggers=[dict(type="abs_leverage", threshold=6.25),
                                                   dict(type="abs_leverage", threshold=25)]) == \
        [False, True, True, False, True, False]

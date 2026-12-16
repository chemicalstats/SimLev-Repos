"""Reihen ohne Schwankung in Python (Gegenstück zu tests/methodik/test-konstante-verlaeufe.R; Sollwerte und
Herleitungen dort): RSI ohne Kursänderung mit dem Vortageswert, Stochastik auf dem RSI 50; Signale bei Gleichstand
ohne Kauf und Verkauf; eine Schwelle der Sharpe-Funktionen; rollierende Korrelation NA mit Hinweis; RSI nach Ehlers
ohne Vorwert NA mit Hinweis; Sammelhinweise der Studien und Abbruch von param_bootstrap mit der Ursache."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _ueb_overfitting as OF, _ind_indicators as IND, _ueb_analysis_tests as AT, _abh_dependence as D
from simlev import _ind_signals as SG, _boo_bootstrap as BS_boo, _stu_bootstrap as BS_stu, _ueb_param_search as PS


def _mit_stderr(f, *a, **k):
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings():
        warnings.simplefilter("ignore")
        r = f(*a, **k)
    return r, err.getvalue()


def test_rsi_vortageswert_und_stochastik_50():
    x = np.array([100, 101, 102, 101, 103] + [103] * 12, dtype=float)
    r = np.asarray(IND.indicator_rsi(x, n=3), dtype=float)
    st = IND.indicator_stochastic(x, n=3, source="rsi", rsi_n=3, smooth_k=1, smooth_d=1)
    assert r[3] == pytest.approx(200 / 3, rel=1e-14)
    assert r[4] == pytest.approx(250 / 3, rel=1e-14)
    assert np.array_equal(r[5:], np.repeat(r[4], 12))
    assert np.array_equal(np.asarray(st["k"], dtype=float)[7:], np.repeat(50.0, 10))


def test_signale_gleichstand():
    kurs = np.repeat(100.0, 2200)
    for s in (SG.signal_ema(kurs, n=200), SG.signal_ema(kurs / 100, n=200), SG.signal_sma(kurs * 1.2345, n=50)):
        assert int(np.sum(s["buy"])) == 0 and int(np.sum(s["sell"])) == 0
    m0 = SG.signal_momentum(kurs, n=20)                 # feste Schwelle: Gleichheit kauft (Hilfe)
    assert int(np.sum(m0["buy"])) == 2180 and int(np.sum(m0["sell"])) == 0
    y = np.concatenate([np.linspace(100, 120, 60), np.repeat(120.0, 140)])
    sy = SG.signal_sma(y, n=20)
    assert int(np.sum(np.asarray(sy["sell"])[80:200])) == 0


def test_sharpe_schwelle():
    rng = np.random.default_rng(4171)
    z = rng.standard_normal(300)
    z = (z - z.mean()) / z.std(ddof=1)
    r1, r2, rn = 1e-3 + 1e-11 * z, 1e-3 + 1e-9 * z, rng.normal(0, 0.01, 300)
    with pytest.raises(ValueError, match="Renditen von x ohne Schwankung"):
        AT.sharpe_test(r1, rn, frequency="day")
    with pytest.raises(ValueError, match="mit Schwankung"):
        OF.sharpe_probabilistic(r1)
    with pytest.raises(ValueError, match="mit Schwankung"):
        AT.sharpe_min_track_record(r1)
    assert np.isfinite(float(AT.sharpe_test(r2, rn, frequency="day")["p_value"]))


def test_rollierende_korrelation_und_ehlers():
    rng = np.random.default_rng(4172)
    n = 400
    dt = pd.bdate_range("2016-01-04", periods=n).date
    a = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
    f = 80 * np.cumprod(1 + rng.normal(0, 0.01, n))
    f[100:260] = f[100]
    d = pd.DataFrame({"date": dt, "a": a, "f": f})
    r, err = _mit_stderr(D.dependence_analysis, d, ["a", "f"], frequency="day", window=20, copulas=False, dcc=False, B=0)
    rc = np.asarray(r["rolling"]["a ~ f"], dtype=float)
    assert int(np.isnan(rc).sum()) - 19 == 140
    assert "140 von 380 Fenstern ohne Schwankung" in err
    e, err = _mit_stderr(IND.indicator_rsi, np.repeat(100.0, n), method="ehlers")
    assert np.isnan(np.asarray(e, dtype=float)).all()
    assert "indicator_rsi: %d Zeilen ohne Schwankung" % (n - 1) in err


def test_studien_ohne_schwankung():
    h = pd.DataFrame({"us": np.ones(300)})
    db = pd.DataFrame({"date": pd.date_range("2012-01-02", periods=301).date, "us": np.repeat(100.0, 301)})
    cfg = BS_boo.bootstrap_config({"us": "us"})
    st = sl.create_strategy(us=sl.asset_config(asset_class="etf", trading="signal", signal_buy="buy", signal_sell="sell"))
    ps, err = _mit_stderr(PS.param_search, db, lambda p: {"strategy": st, "signal": lambda df: SG.signal_sma(df["us"], n=p["n"])},
                          PS.param_space(n=[10.0, 20.0, 40.0]), burn_in=50)
    assert np.isnan(ps["results"]["sharpe"].to_numpy(dtype=float)).all()
    assert "param_search: 3 von 3 Punkten ohne Zielgröße sharpe" in err
    with pytest.raises(ValueError, match="param_bootstrap: kein Suchpunkt mit Zielgröße sharpe"):
        _mit_stderr(OF.param_bootstrap, ps, h, cfg, method="raw", n=2, progress=False)
    b, err = _mit_stderr(BS_stu.bootstrap_study, h, cfg, strategies={"bh": sl.create_strategy(us=sl.asset_config(asset_class="etf", trading="bnh"))},
                         method="raw", n=2, seed=1, progress=False)
    assert "bootstrap_study: 2 von 2 Läufen" in err


def test_momente_rauschschwelle():
    g = 100 * 1.0001 ** np.arange(400)
    rg = np.diff(g) / g[:-1]
    assert np.isnan(sl._pz_sim.calculate_skewness(rg)) and np.isnan(sl._pz_sim.calculate_kurtosis(rg))


def test_ehlers_keltner_ohne_ausloeschung():
    # seit 1.7.1; Sollwerte und Herleitung in tests/methodik/test-konstante-verlaeufe.R
    for c0 in (1.0, 1000.0, 1e6):
        r, _ = _mit_stderr(IND.indicator_rsi, c0 + np.array([0.0, 1, 1]), method="ehlers", gamma=0.6)
        r = np.asarray(r, dtype=float)
        assert np.isnan(r[0])
        np.testing.assert_allclose(r[1:], [3400 / 49, 7500 / 101], rtol=1e-14, atol=0)
    soll = 0.5 + (2 / 3) ** np.arange(59) / 8
    for c0 in (1.0, 1000.7):
        b, _ = _mit_stderr(IND.indicator_bands, c0 * np.r_[1.0, np.full(59, 2.0)], type="keltner", n=2, k=2)
        p = np.asarray(b["pctb"], dtype=float)
        assert np.isnan(p[:2]).all()
        np.testing.assert_allclose(p[2:], soll[1:], rtol=1e-14, atol=0)


def test_eigenzerlegung_subnormal():
    # seit 1.7.1: s (2 1; 1 2) mit s = 2^-1060 bzw. 2^-1072: Eigenwerte 3 s und s exakt (bis 1.7.0 NaN)
    import math
    for k in (-1060, -1072):
        s = math.ldexp(1.0, k)
        e = sl._pz_gla.eigen_sym(np.array([[2.0, 1.0], [1.0, 2.0]]) * s)
        assert list(e["values"]) == [3 * s, s]
        np.testing.assert_allclose(e["vectors"], np.array([[1.0, 1.0], [1.0, -1.0]]) / math.sqrt(2), rtol=1e-15)

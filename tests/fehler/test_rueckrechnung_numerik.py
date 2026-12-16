"""Numerikbausteine und Rückrechnung in Python (Gegenstück zu tests/methodik/test-rueckrechnung-numerik.R; Sollwerte
und Herleitungen dort): Konditionsprüfung des SPD-Lösers, Regression mit winzigen Spalten, fehlende Werte der
rollierenden Volatilität, gewichtete Stichprobe ohne Zurücklegen, hybrides Ziel in Einheiten von drag, Rechnung auf
Handelszeilen, Achsenabschnitt je Kalendertag, kein Rückwärtsfüllen, Reststreuung."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import (
    _abh_lib, _gzu_lib, _pz_boo as LM_boo, _pz_gfe as LM_gfe, _pz_gla as LA_pz_gla, _gla_lib_linalg as LA_gla
)


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return f(*a, **k)


def test_spd_kondition():
    A = lambda d: np.array([[1.0, 1 - d], [1 - d, 1.0]])   # noqa: E731
    d = 2.0 ** -30
    np.testing.assert_allclose(LA_pz_gla.solve_spd(A(d), np.array([1.0, 0.0])), np.array([1, -(1 - d)]) / (2 * d - d * d),
                               rtol=1e-6)
    with pytest.raises(Exception, match="numerisch singul"):
        LA_pz_gla.solve_spd(A(2.0 ** -52), np.array([1.0, 0.0]))
    H = lambda n: 1.0 / (np.arange(n)[:, None] + np.arange(n)[None, :] + 1)   # noqa: E731
    np.testing.assert_allclose(np.ravel(LA_pz_gla.solve_spd(H(10), H(10) @ np.ones(10))), np.ones(10), rtol=1e-2)
    with pytest.raises(Exception, match="numerisch singul"):
        LA_pz_gla.solve_spd(H(12), np.ones(12))


def test_lsfit_unterlauf():
    rng = np.random.default_rng(2)
    X = np.column_stack([np.ones(50), rng.normal(size=50)])
    y = X @ [1.0, 2.0] + rng.normal(0, 0.1, 50)
    b = np.asarray(LA_gla.lsfit(X, y)["coefficients"])
    for k in (500, 540, 600):
        f = LA_gla.lsfit(X * 2.0 ** -k, y)
        np.testing.assert_allclose(np.asarray(f["coefficients"]), b * 2.0 ** k, rtol=1e-12)


def test_rollierende_volatilitaet():
    x = 1 + np.array([0.01, -0.02, 0.015, np.nan, 0.01, -0.01, 0.02, 0.005])
    v = LM_gfe.rolling_vol(x, 3)
    assert list(np.isnan(v)) == [False, False, False, True, True, True, False, False]
    with pytest.raises(Exception, match="Zeile 4 fehlt"):
        LM_boo.assign_regimes(v, np.array([0.0, 0.01, 1.0]))


def test_stichprobe_gewichte():
    w = np.array([1.0, 2.0, 3.0]) / 6
    st = _abh_lib.main_stream(11, "test")
    S = np.array([_gzu_lib.sample(3, 2, prob=w, stream=st) for _ in range(20000)])
    assert (S[:, 0] != S[:, 1]).all()
    p = np.bincount(S.ravel(), minlength=4)[1:] / 20000
    np.testing.assert_allclose(p, [5 / 12, 11 / 15, 17 / 20], atol=0.02)
    with pytest.raises(Exception, match="nicht endlich"):
        _gzu_lib.sample(2, 2, prob=np.array([1e308, 1e308]))


def _bc_daten(rausch=5e-4, seed=1):
    rng = np.random.default_rng(seed)
    dh = pd.bdate_range("2012-01-02", periods=1142)
    m = len(dh)
    x = rng.normal(3e-4, 0.01, m)
    dd = np.r_[1.0, np.diff(dh.values.astype("datetime64[D]").astype(float))]
    etf = 50 * np.cumprod(1 + 2 * x - 1.5 / 100 * dd / 360 - 0.6 / 100 * dd / 365 + rng.normal(0, rausch, m))
    etf[: m // 2] = np.nan
    return pd.DataFrame({"date": dh, "idx": 100 * np.cumprod(1 + x), "etf": etf, "rate": 1.5})


def test_hybrid_einheiten():
    b = _bc_daten()

    def f(obj, **k):
        return float(_still(sl.backcast_fit, b, "etf", "idx", ter=0.6, leverage=2, rate="rate", validate=False,
                            objective=obj, fit=[], fixed={"drag": 0.4}, **k)["loss_value"])
    A, B = f("return", loss="mse"), f("level", loss="mse")
    t = b["date"].to_numpy()[b["etf"].notna().to_numpy()].astype("datetime64[D]").astype(float)
    cl = np.mean(((t - t[0]) / 36500) ** 2)
    cr = np.mean((np.diff(t) / 36500) ** 2)
    assert f("hybrid", hybrid_weight=0.3) == pytest.approx(np.sqrt(0.3 * A / cr + 0.7 * B / cl), rel=1e-12)


def test_tabellenform():
    th = _bc_daten()
    kal = pd.date_range(th["date"].iloc[0], th["date"].iloc[-1], freq="D")
    roh = pd.DataFrame({"date": kal}).merge(th[["date", "idx", "etf"]], on="date", how="left")
    roh["rate"] = 1.5
    for m in ("structural", "linear"):
        fs = [_still(sl.backcast_fit, d, "etf", "idx", ter=0.6, leverage=2, rate="rate", model=m, objective="hybrid",
                     validate=False) for d in (th, roh)]
        assert fs[0]["params"]["drag"] == fs[1]["params"]["drag"]
        v = [np.asarray(_still(sl.backcast, fit=f)["value"], dtype=float) for f in fs]
        np.testing.assert_array_equal(v[1][roh["date"].isin(th["date"]).to_numpy()], v[0])


def test_linear_je_kalendertag():
    d = _bc_daten()
    x = np.r_[np.nan, np.diff(d["idx"]) / d["idx"].to_numpy()[:-1]]
    dd = np.r_[1.0, np.diff(d["date"].values.astype("datetime64[D]").astype(float))]
    y = -2e-5 * dd + 1.8 * x
    k = np.flatnonzero(d["etf"].notna().to_numpy())
    p = d["etf"].to_numpy().copy()
    p[k] = p[k[0]] * np.cumprod(np.r_[1.0, 1 + y[k[1:]]])
    d["etf"] = p
    f = _still(sl.backcast_fit, d, "etf", "idx", model="linear", validate=False, fit=[])
    np.testing.assert_allclose(np.asarray(f["regression"]["coef"]), [-2e-5, 1.8], rtol=1e-9)


def test_ohne_rueckwaertsfuellen_und_reststreuung():
    rng = np.random.default_rng(4)
    n = 3000
    d = pd.DataFrame({"date": pd.date_range("2010-01-04", periods=n, freq="D")})
    x = rng.normal(2e-4, 0.01, n)
    d["idx"] = 100 * np.cumprod(1 + x)
    d["etf"] = 50 * np.cumprod(1 + x + rng.normal(0, 0.01, n))
    d.loc[:1499, "etf"] = np.nan
    d["zins"] = np.r_[np.full(30, np.nan), np.full(n - 30, 2.0)]
    b = _still(sl.backcast, data=d, product="etf", index="idx", leverage=2, rate="zins")
    assert int(np.flatnonzero(~np.isnan(np.asarray(b["value"], dtype=float)))[0]) == 30
    f = _still(sl.backcast_fit, d, "etf", "idx", model="linear", validate=False)
    b0 = _still(sl.backcast, fit=f)
    b1 = _still(sl.backcast, fit=f, residuals="none")
    pd.testing.assert_frame_equal(pd.DataFrame(b0), pd.DataFrame(b1))
    r1 = _still(sl.backcast, fit=f, residuals="resample", seed=1)
    r2 = _still(sl.backcast, fit=f, residuals="resample", seed=1)
    np.testing.assert_array_equal(np.asarray(r1["value"], dtype=float), np.asarray(r2["value"], dtype=float))
    bk = (np.asarray(b0["source"]) == "backcast") & ~np.isnan(np.asarray(b0["return"], dtype=float))
    sp = np.nanstd(np.diff(d["etf"]) / d["etf"].to_numpy()[:-1], ddof=1)
    assert np.std(np.asarray(r1["return"], dtype=float)[bk], ddof=1) / sp == pytest.approx(1, abs=0.1)
    with pytest.raises(Exception, match="braucht einen Fit"):
        _still(sl.backcast, data=d, product="etf", index="idx", residuals="resample")

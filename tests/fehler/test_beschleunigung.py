"""indicator_roc mit accel (Beschleunigung, experimentell) in Python (Gegenstück zu
tests/methodik/test-beschleunigung.R; Sollwerte und Herleitungen dort): Handrechnung je type, skip, Glättung, Anlauf,
Lücken, Fassung der Quelle in Monaten (Gl. 1 und 3), Reihe ohne Schwankung, Kurse mal Konstante, Meldungen und der
Hinweis "experimentell"."""
import contextlib
import io

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _pz_ipr

X = np.array([100., 102., 101., 105., 107., 106., 110., 112., 111., 115.])
NA4 = [np.nan] * 4


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()):
        return f(*a, **k)


def _gleich(a, b):
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    return a.shape == b.shape and bool(np.all((a == b) | (np.isnan(a) & np.isnan(b))))


def test_zeilen_handrechnung():
    assert _gleich(_still(sl.indicator_roc, X, n=2, type="diff", accel=2), NA4 + [5, -2, -3, 5, -2, -3])
    r = NA4 + [(X[t] / X[t - 2] - 1) - (X[t - 2] / X[t - 4] - 1) for t in range(4, 10)]
    np.testing.assert_allclose(_still(sl.indicator_roc, X, n=2, accel=2), r, rtol=1e-12)
    lx = np.log(X)
    l_ = NA4 + [(lx[t] - lx[t - 2]) - (lx[t - 2] - lx[t - 4]) for t in range(4, 10)]
    np.testing.assert_allclose(_still(sl.indicator_roc, X, n=2, type="log", accel=2), l_, rtol=1e-12)
    assert _gleich(_still(sl.indicator_roc, X, n=3, skip=1, type="diff", accel=2), [np.nan] * 5 + [5, -2, -3, 5, -2])
    assert _gleich(_still(sl.indicator_roc, X, n=2, type="sign", accel=2), NA4 + [0] * 6)
    assert _gleich(_still(sl.indicator_roc, X, n=1, type="diff", accel=3), NA4 + [0] * 6)


def test_glaettung_anlauf():
    na5 = [np.nan] * 5
    assert _gleich(_still(sl.indicator_roc, X, n=2, type="diff", accel=2, smooth=2), na5 + [1.5, -2.5, 1, 1.5, -2.5])
    assert _gleich(_still(sl.indicator_roc, X, n=2, type="diff", accel=2, smooth=2, ma="wilder"),
                   na5 + [1.5, -0.75, 2.125, 0.0625, -1.46875])
    np.testing.assert_allclose(_still(sl.indicator_roc, X, n=2, type="diff", accel=2, smooth=2, ma="ema"),
                               na5 + [1.5, -1.5, 17 / 6, -7 / 18, -115 / 54], rtol=1e-12)
    assert list(np.flatnonzero(~np.isnan(_still(sl.indicator_roc, X, n=3, accel=4))) + 1) == [8, 9, 10]
    assert list(np.flatnonzero(~np.isnan(_still(sl.indicator_roc, X, n=2, accel=2, smooth=3))) + 1) == [7, 8, 9, 10]


def test_luecken():
    y = np.r_[X, 117, 116, 120, 119]
    y[5] = np.nan
    soll = np.full(14, np.nan)
    for t in [2, 3, 4] + list(range(8, 14)):
        soll[t] = y[t] - 2 * y[t - 1] + y[t - 2]
    assert _gleich(_still(sl.indicator_roc, y, n=1, type="diff", accel=1), soll)


def test_quelle_monate():
    tage = pd.date_range("2000-01-01", periods=30, freq="MS")
    p = np.round(100 * np.exp(np.cumsum(0.03 * np.sin(np.arange(1, 31) * 1.3))), 4)
    d = pd.DataFrame({"date": tage, "a": p})
    r = lambda t, f: p[t] / p[t - f] - 1   # noqa: E731
    g1 = [np.nan] * 12 + [r(t, 6) - r(t - 6, 6) for t in range(12, 30)]
    g3 = [np.nan] * 18 + [r(t - 6, 6) - r(t - 12, 6) for t in range(18, 30)]
    np.testing.assert_allclose(_still(sl.indicator_roc, d, columns="a", n=6, unit="months", accel=6)["a"], g1,
                               rtol=1e-12)
    np.testing.assert_allclose(_still(sl.indicator_roc, d, columns="a", n=12, skip=6, unit="months", accel=6)["a"],
                               g3, rtol=1e-12)
    dd = pd.DataFrame({"date": pd.to_datetime(["2024-01-29", "2024-01-31", "2024-02-29", "2024-03-29", "2024-03-31"]),
                       "a": [100., 104., 110., 120., 121.]})
    a = _still(sl.indicator_roc, dd, columns="a", n=1, type="diff", unit="months", accel=1)["a"].to_numpy()
    assert a[4] == (121 - 110) - (110 - 104)


def test_ohne_schwankung_und_skalierung():
    g = 100 * 1.0003 ** np.arange(40)
    assert _gleich(_still(sl.indicator_roc, g, n=5, accel=5), [np.nan] * 10 + [0] * 30)
    assert _gleich(_still(sl.indicator_roc, g, n=5, type="log", accel=5, smooth=3), [np.nan] * 12 + [0] * 28)
    buf = io.StringIO()
    with contextlib.redirect_stderr(buf):
        sl.indicator_roc(g, n=5, accel=5)
    assert "Spalte(n) 'x' ohne Schwankung" in buf.getvalue()
    assert np.all(_still(sl.indicator_roc, g, n=5, type="diff", accel=5)[10:] > 0)
    z = 100 * np.cumprod(1 + np.random.default_rng(7).normal(0, 0.01, 80))
    assert _gleich(_still(sl.indicator_roc, 2 * z, n=5, type="diff", accel=3),
                   2 * _still(sl.indicator_roc, z, n=5, type="diff", accel=3))
    assert _gleich(_still(sl.indicator_roc, 4 * z, n=5, accel=3), _still(sl.indicator_roc, z, n=5, accel=3))


def test_meldungen_und_hinweis(monkeypatch):
    with pytest.raises(ValueError, match="smooth gilt nur mit accel"):
        _still(sl.indicator_roc, X, n=2, smooth=3)
    with pytest.raises(ValueError, match="ma gilt nur mit smooth"):
        _still(sl.indicator_roc, X, n=2, accel=2, ma="ema")
    with pytest.raises(ValueError, match="accel"):
        _still(sl.indicator_roc, X, n=2, accel=0)
    monkeypatch.delenv("SIMLEV_EXPERIMENTAL", raising=False)
    _pz_ipr._experimentell_neu()
    texte = []
    for kw in (dict(accel=2), dict(accel=2), dict()):
        buf = io.StringIO()
        with contextlib.redirect_stderr(buf):
            sl.indicator_roc(X, n=2, **kw)
        texte.append(buf.getvalue())
    assert "indicator_roc(accel) ist experimentell" in texte[0] and texte[1] == "" and texte[2] == ""
    _pz_ipr._experimentell_neu()
    monkeypatch.setenv("SIMLEV_EXPERIMENTAL", "0")
    buf = io.StringIO()
    with contextlib.redirect_stderr(buf):
        sl.indicator_roc(X, n=2, accel=2)
    assert buf.getvalue() == ""
    _pz_ipr._experimentell_neu()

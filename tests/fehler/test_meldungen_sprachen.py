"""Meldungen, Sprachgleichheit und R-Nachbildung in Python (Gegenstück zu tests/methodik/test-meldungen-sprachen.R;
Sollwerte und Herleitungen dort): unsortierte Tabellen mit Hinweis sortiert (Ergebnis je Zeile in der Folge der
Eingabe), series_check bei 0 Zeilen, Datumstexte nach einer Regel, Abbruch und Warnung bei unmöglichen bzw.
wirkungslosen Angaben, häufige Argumente nach Stellung, var(use) in Regeltexten, Byte-Texte."""
import contextlib
import io
import os
import time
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


def _daten():
    rng = np.random.default_rng(11)
    n = 300
    d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n, freq="D")})
    d["A"] = 100 * np.cumprod(1 + rng.normal(0, 0.01, n))
    d["B"] = 100 * np.cumprod(1 + rng.normal(0, 0.005, n))
    o = np.r_[1, 0, n - 1, 2:n - 1]
    return d, o, d.iloc[o]


def test_unsortiert_sortieren_mit_hinweis():
    d, o, u = _daten()
    s1, _, _ = _mit(sl.signal_sma, d, 20, column="A", lag=1)
    s2, m, _ = _mit(sl.signal_sma, u, 20, column="A", lag=1)
    assert "nicht nach 'date' sortiert" in m
    assert np.array_equal(np.asarray(s2["buy"]), np.asarray(s1["buy"])[o])
    assert np.array_equal(np.asarray(s2["sell"]), np.asarray(s1["sell"])[o])
    i1 = sl.indicator_ma(d, n=20, columns="A")
    i2, _, _ = _mit(sl.indicator_ma, u, n=20, columns="A")
    assert np.array_equal(i2["A"].to_numpy(), i1["A"].to_numpy()[o], equal_nan=True)
    assert np.array_equal(i2["date"].to_numpy(), u["date"].to_numpy())
    m1 = sl.momentum_score(d, ["A", "B"], lookbacks=1)
    m2, _, _ = _mit(sl.momentum_score, u, ["A", "B"], lookbacks=1)
    assert np.array_equal(np.asarray(m2), np.asarray(m1)[o], equal_nan=True)
    l2, _, _ = _mit(sl.series_leverage, u, "A", leverage=2)
    assert np.array_equal(np.asarray(l2), np.asarray(sl.series_leverage(d, "A", leverage=2))[o], equal_nan=True)
    t2, _, _ = _mit(sl.series_trading_days, u, "A")
    assert np.array_equal(t2, np.asarray(sl.series_trading_days(d, "A"))[o])
    d2, u2 = d.assign(y=3.0), u.assign(y=3.0)
    b1 = sl.index_bond(d2, "y")
    b2, _, _ = _mit(sl.index_bond, u2, "y")
    assert np.array_equal(np.asarray(b2), np.asarray(b1)[o])
    assert np.array_equal(b2.duration, np.asarray(b1.duration)[o])
    w1 = sl.tactical_glidepath(d, {"A": 1, "B": 0}, {"A": 0, "B": 1})
    w2, _, _ = _mit(sl.tactical_glidepath, u, {"A": 1, "B": 0}, {"A": 0, "B": 1})
    assert np.array_equal(np.asarray(w2["A"]), np.asarray(w1["A"]))
    v = u.copy()
    v.iloc[4, 0] = pd.NaT
    with pytest.raises(ValueError, match="darf kein NA"):
        _mit(sl.signal_sma, v, 20, column="A", lag=1)


def test_series_check_ohne_zeilen():
    d, _, _ = _daten()
    r = sl.series_check(d.iloc[0:0])
    assert list(r["issues"]["type"]) == ["keine Daten (0 Zeilen)"]
    assert pd.isna(r["issues"]["date"].iloc[0])


def test_datumstexte_eine_regel():
    d, _, _ = _daten()

    def gp(st):
        return sl.tactical_glidepath(d, {"A": 1, "B": 0}, {"A": 0, "B": 1}, start=st)
    for st in ("2020-01-011", "05-01-2020"):
        with pytest.raises(ValueError, match="start muss ein einzelnes Datum"):
            gp(st)
    assert gp("2020/01/05").equals(gp("2020-01-05"))
    with pytest.raises(ValueError, match="start muss ein einzelnes Datum"):
        sl.simulation(d, {"A": {"share": 0.5, "asset_class": "etf", "trading": "bnh"},
                          "B": {"share": 0.5, "asset_class": "etf", "trading": "bnh", "start": "2020-02-011"}})
    dd = pd.DataFrame({"date": pd.date_range("2024-02-01", "2024-06-30", freq="D")})
    dd["A"] = 100 + np.arange(1, len(dd) + 1) / 10
    st = pd.Timestamp("2024-03-01 00:00", tz="Europe/Berlin")
    r, _, _ = _mit(sl.simulation, dd, sl.create_strategy(A=sl.asset_config()), 1000, dca=sl.dca_plan(100, 1, days=29, start=st))
    k = np.flatnonzero(np.diff(np.asarray(r["invested"])) > 0) + 1
    assert [str(x)[:10] for x in dd["date"].to_numpy()[k]] == ["2024-03-29", "2024-04-29", "2024-05-29", "2024-06-29"]


def test_reihen_vor_jahr_1_wie_einzeldaten():
    from simlev._kon_data_prep import _to_date

    def m(w, z):
        return '%s: Zeile %d muss ein einzelnes Datum sein (Date oder "JJJJ-MM-TT").' % (w, z)
    tg = np.datetime64("0001-01-01") + np.array([1, -1, 2, 3]).astype("timedelta64[D]")
    dv = pd.DataFrame({"date": tg, "A": [1.0, 2.0, 3.0, 4.0]})
    st = sl.create_strategy(A=sl.asset_config(share=1))
    for f, w in ((lambda: sl.simulation(dv, st), "simulation: date"), (lambda: sl.series_check(dv), "series_check: date"),
                 (lambda: sl.simulation(pd.DataFrame({"date": ["0001-01-02", "0000-12-31"], "A": [1.0, 2.0]}), st),
                  "simulation: date")):
        with pytest.raises(ValueError) as e:
            _mit(f)
        assert str(e.value) == m(w, 2)
    assert str(_to_date(np.datetime64("0001-01-01"), "x")[0]) == "0001-01-01"
    with pytest.raises(ValueError) as e:
        _to_date("0000-06-01", "x", strict=False)
    assert str(e.value) == m("x", 1)


def test_as_date_utc_in_regeltexten():
    d, _, _ = _daten()
    alt = os.environ.get("TZ")
    os.environ["TZ"] = "Asia/Tokyo"
    time.tzset()
    try:
        def w(e):
            return float(sl.tactical_rules(d, [{"when": e, "weights": {"A": 1}}], {"B": 1})["A"].iloc[0])
        assert w('A > 0 & as.Date("86399", format = "%s") == as.Date("1970-01-01")') == 1
        assert w('A > 0 & as.Date("2020-01-01 20:00 -0200", tryFormats = "%Y-%m-%d %H:%M %z") == as.Date("2020-01-01")') == 1
    finally:
        if alt is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = alt
        time.tzset()


def test_abbruch_und_warnung():
    d, _, _ = _daten()
    with pytest.raises(ValueError, match="kleiner als 200"):
        sl.asset_config(spread=200)
    with pytest.raises(ValueError, match="kleiner als 200"):
        sl.simulation(d, {"A": {"share": 1, "asset_class": "etf", "trading": "bnh", "spread": 250}})
    assert _mit(sl.asset_config, spread=20)[2] == ""
    assert "über 20" in _mit(sl.asset_config, spread=20.5)[2]
    assert "keine Wirkung" in _mit(sl.asset_config, signal_buy="kauf")[2]
    assert "keine Wirkung" in _mit(sl.asset_config, "etf", deliverable=True)[2]
    assert _mit(sl.asset_config, "etc", deliverable=True)[2] == ""
    dm = pd.DataFrame({"date": pd.date_range("2000-01-01", periods=121, freq="MS") + pd.Timedelta(days=27),
                       "value": 100 * 1.005 ** np.arange(121)})
    assert sl.withdrawal_cohorts(dm, years=10, wrap=True)["returns"].shape == (10, 120)
    with pytest.raises(ValueError, match="132 Monate.*120 Monatsrenditen"):
        sl.withdrawal_cohorts(dm, years=11, wrap=True)
    r, _, w = _mit(sl.withdrawal_simulation, np.full((24, 3), 1.004), years=3, frequency="month", inflation=2)
    assert "36 Perioden" in w and "24 Perioden" in w
    assert r["years"] == 2
    res, _, _ = _mit(sl.simulation, d, sl.create_strategy(A=sl.asset_config()))
    r2, _, _ = _mit(sl.simulation, d.assign(date=d["date"] + pd.Timedelta(days=1)), sl.create_strategy(A=sl.asset_config()))
    with pytest.raises(ValueError, match="anderes Datum am Tag 1: 2020-01-02 statt 2020-01-01"):
        sl.plot(res, compare=r2)


def test_argumente_nach_stellung():
    d, _, _ = _daten()
    s = sl.create_strategy(A=sl.asset_config("etf", "bnh", 1.0))
    a, _, _ = _mit(sl.simulation, d, s, 5000)
    b, _, _ = _mit(sl.simulation, d, s, start_value=5000)
    assert np.array_equal(a["worth"], b["worth"])
    assert sl.asset_config("etc", "bnh", 0.5, 0.1)["spread"] == 0.1
    assert sl.rebalance_plan(1)["span"] == 1
    assert sl.withdrawal_rule("constant")["type"] == "constant"
    assert sl.tax_profile(26.375) == sl.tax_profile(rate=26.375)
    d2 = d.assign(y=3.0)
    assert np.array_equal(sl.index_bond(d2, "y"), sl.index_bond(d2, yield_="y"))


def test_var_use_wie_r():
    d, _, _ = _daten()

    def w(e):
        x = np.array([1.0, np.nan, 3.0])  # noqa: F841 (im Regeltext)
        z = np.array([np.nan, np.nan])  # noqa: F841
        return float(sl.tactical_rules(d, [{"when": "A > 0 & " + e, "weights": {"A": 1}}], {"B": 1})["A"].iloc[0])
    assert w('is.na(var(x, use = "everything"))') == 1
    with pytest.raises(ValueError, match="missing observations in cov/cor"):
        w('var(x, use = "all.obs") == 2')
    for us in ("complete.obs", "na.or.complete", "pairwise.complete.obs", "c", "n", "p"):
        assert w('var(x, use = "%s") == 2' % us) == 1
    with pytest.raises(ValueError, match="no complete element pairs"):
        w('var(z, use = "complete.obs") > 0')
    assert w('is.na(var(z, use = "na.or.complete")) & is.na(var(z, use = "pairwise.complete.obs"))') == 1
    with pytest.raises(ValueError, match="invalid 'use' argument"):
        w('var(x, use = "zz") > 0')
    assert w("var(x, na.rm = TRUE) == 2") == 1


def test_byte_texte_abgelehnt():
    d, _, _ = _daten()
    xb = np.array([b"up", b"down"])  # noqa: F841 (im Regeltext)
    with pytest.raises(ValueError, match="Byte-Texte"):
        sl.tactical_rules(d, [{"when": 'A > 0 & xb[1] == "up"', "weights": {"A": 1}}], {"B": 1})
    xs = np.array(["up", "down"])  # noqa: F841
    r = sl.tactical_rules(d, [{"when": 'A > 0 & xs[1] == "up"', "weights": {"A": 1}}], {"B": 1})
    assert float(r["A"].iloc[0]) == 1

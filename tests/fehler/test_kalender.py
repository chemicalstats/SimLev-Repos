"""Kalender und Datenmodell in Python (Gegenstück zu tests/methodik/test-kalender.R): Zeilen ohne Kurs in einer Tabelle
sind keine Handelstage (Sollwerte aus Handrechnung, siehe dort), Rollen je Spalte (series_roles, series_align(roles=))
mit den Meldungen und der Haltbarkeit in pandas; Stufenreihen in Kalendertagen, Verzug von Makroreihen,
Kalendertabellen ohne filled und Signalspalten in simulation()."""
import datetime as dt

import numpy as np
import pandas as pd
import pytest

import simlev as sl

TAGE6 = [dt.date(2024, 1, 2), dt.date(2024, 1, 3), dt.date(2024, 1, 4), dt.date(2024, 1, 5), dt.date(2024, 1, 8),
         dt.date(2024, 1, 9)]


def test_zeile_ohne_kurs(capsys):
    d = pd.DataFrame({"date": TAGE6, "A": [1, 2, np.nan, 4, 5, 6.0], "B": [2, 1, 3, 5, np.nan, 4.0]})
    sma = sl.indicator_ma(d, columns="A", n=2)
    assert "indicator_ma: Spalte 'A': 1 Zeilen ohne Kurs (NA) zählen nicht als Handelstage" in capsys.readouterr().err
    np.testing.assert_array_equal(sma["A"].to_numpy(), [np.nan, 1.5, 1.5, 3, 4.5, 5.5])
    ema = sl.indicator_ma(d, columns="A", n=2, method="ema")["A"].to_numpy()
    np.testing.assert_allclose(ema[1:], [3 / 2, 3 / 2, 19 / 6, 79 / 18, 295 / 54], rtol=1e-14)
    kor = sl.indicator_correlation(d, columns="A", y="B", n=3)["A"].to_numpy()
    np.testing.assert_allclose(kor[3:], [48 / np.sqrt(3276), 48 / np.sqrt(3276), 18 / np.sqrt(624)], rtol=1e-14)
    assert np.isnan(kor[:3]).all()
    for td in ("auto", "all"):
        np.testing.assert_array_equal(sl.series_trading_days(d, "A", trading_days=td), [1, 1, 0, 1, 1, 1])
    np.testing.assert_array_equal(sl.signal_sma(data=d, column="A", n=2)["buy"], [0, 1, 1, 1, 1, 1])
    # Vektor wie bisher: NA beendet einen Abschnitt
    np.testing.assert_array_equal(sl.indicator_ma(np.array([1, 2, np.nan, 4, 5, 6.0]), n=2),
                                  [np.nan, 1.5, np.nan, np.nan, 4.5, 5.5])


def test_rollen():
    d = pd.DataFrame({"date": pd.date_range("2024-01-01", periods=4).date, "spx": [100.0, 101, 102, 103],
                      "zins": [3.5, 3.5, 3.75, 3.75]})
    assert sl.series_roles(d) == {}
    r = sl.series_roles(sl.series_roles(d, {"zins": "stufe"}), {"spx": "kurs"})
    assert list(sl.series_roles(r).items()) == [("spx", "kurs"), ("zins", "stufe")]
    assert "roles" not in d.attrs                                   # Eingabe unverändert
    assert sl.series_roles(sl.series_roles(r, {"zins": None})) == {"spx": "kurs"}
    assert sl.series_roles(r.iloc[1:3]) == {"spx": "kurs", "zins": "stufe"}
    assert sl.series_roles(sl.series_roles(r, pd.Series({"spx": None, "zins": None}))) == {}
    for bad, text in (({"x": "stufe"}, "series_roles: roles nennt Spalte(n) 'x', die es nicht gibt"),
                      ({"date": "kurs"}, "roles nennt Spalte(n) 'date'"),
                      ({"zins": "zins"}, "roles muss ein nach Spalten benannter Vektor"),
                      ("stufe", "roles muss ein nach Spalten benannter Vektor"),
                      (pd.Series(["kurs", "stufe"], index=["zins", "zins"]), "roles darf keine doppelten Namen")):
        with pytest.raises(ValueError, match=text.replace("(", r"\(").replace(")", r"\)")):
            sl.series_roles(d, bad)
    a = pd.DataFrame({"date": pd.date_range("2024-01-01", periods=10).date, "value": 100 + np.arange(10.0)})
    z = pd.DataFrame({"date": [dt.date(2024, 1, 1), dt.date(2024, 1, 6)], "value": [3.5, 3.75]})
    ohne = sl.series_align(spx=a, zins=z)
    mit = sl.series_align(spx=a, zins=z, roles={"zins": "stufe"})
    assert mit.attrs["roles"] == {"zins": "stufe"} and "roles" not in ohne.attrs
    pd.testing.assert_frame_equal(mit, ohne)
    with pytest.raises(ValueError, match="roles nennt Spalte"):
        sl.series_align(spx=a, zins=z, roles={"eu": "kurs"})


def test_hinweis_ruhig(capsys):
    zt = pd.DataFrame({"date": pd.date_range("2024-01-07", periods=60).date, "zins": np.repeat([3.5, 3.75, 4.0], 20)})
    sl.indicator_ma(zt, columns="zins", n=5)
    assert 'mit series_roles() als Rolle "stufe" angeben' in capsys.readouterr().err
    sl.indicator_ma(sl.series_roles(zt, {"zins": "kurs"}), columns="zins", n=5)
    err = capsys.readouterr().err
    assert "series_roles" not in err and "42 Werktage mit unverändertem Kurs (vermutlich Feiertage)" in err
    sl.indicator_ma(sl.series_roles(zt, {"zins": "stufe"}), columns="zins", n=5)
    assert capsys.readouterr().err == ""
    sl.signal_sma(data=sl.series_roles(zt, {"zins": "stufe"}), column="zins", n=5, lag=1)
    assert capsys.readouterr().err == ""


Q1 = pd.date_range("2024-01-01", "2024-03-31")
ZINS_Q1 = np.where(Q1 < "2024-02-01", 2.0, np.where(Q1 < "2024-03-01", 3.5, 1.0))
WT_Q1 = np.asarray(Q1.dayofweek < 5)


def _erst(v, tage):
    return str(pd.Timestamp(np.asarray(tage)[int(np.argmax(np.asarray(v)))]).date())


def test_stufe_kalendertage():
    dk = sl.series_roles(pd.DataFrame({"date": Q1, "zins": ZINS_Q1}), {"zins": "stufe"})
    dh = dk[WT_Q1].reset_index(drop=True)
    assert sl.series_roles(dh) == {"zins": "stufe"}
    a = sl.signal_threshold(dk, column="zins", buy=3, sell=1.5, lag=3)
    b = sl.signal_threshold(dh, column="zins", buy=3, sell=1.5, lag=3)
    assert (_erst(a["buy"], Q1), _erst(a["sell"], Q1)) == ("2024-02-04", "2024-03-04")
    assert (_erst(b["buy"], dh["date"]), _erst(b["sell"], dh["date"])) == ("2024-02-05", "2024-03-04")
    np.testing.assert_array_equal(a["buy"][WT_Q1], b["buy"])
    m1 = sl.indicator_ma(dk, columns="zins", n=10)["zins"].to_numpy()
    m2 = sl.indicator_ma(dh, columns="zins", n=10)["zins"].to_numpy()
    np.testing.assert_allclose(m1[[31, 35]], [2.15, 2.75], rtol=1e-14)
    np.testing.assert_array_equal(m2, m1[WT_Q1])
    dl = dh.copy()
    dl.loc[dl["date"] == "2024-02-05", "zins"] = np.nan
    m3 = sl.indicator_ma(dl, columns="zins", n=10)
    np.testing.assert_allclose(m3["zins"][dl["date"] == "2024-02-05"].to_numpy(), [2.75], rtol=1e-14)
    assert bool(np.all(sl.series_trading_days(dh, "zins")))
    d3 = sl.series_roles(pd.DataFrame({"date": Q1, "zins": ZINS_Q1, "spx": 100 + np.cumsum(WT_Q1.astype(float))}),
                         {"zins": "stufe"})
    cc = sl.signal_threshold(d3, column="zins", buy=3, sell=1.5, lag=3, lag_column="spx")
    assert _erst(cc["buy"], Q1) == "2024-02-06"
    with pytest.raises(ValueError, match="signal_threshold: lag_column braucht eine Tabelle"):
        sl.signal_threshold(ZINS_Q1, buy=3, sell=1.5, lag_column="spx")


def test_makro_verzug(capsys):
    cpi = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=6, freq="MS"), "value": 100.0 + np.arange(6)})
    cpi["release"] = pd.date_range("2020-02-01", periods=6, freq="MS") + pd.Timedelta(days=13)
    dd = pd.Series(pd.date_range("2020-01-01", "2020-06-30"))
    v0 = sl.series_align_macro(dd, cpi)
    assert "ohne lag gilt ein Wert erst einen Kalendermonat" in capsys.readouterr().err
    v1 = sl.series_align_macro(dd, cpi, release="release")

    def an(v, tage):
        return [v[int(np.flatnonzero(dd == t)[0])] for t in tage]
    np.testing.assert_array_equal(an(v0, ["2020-01-31", "2020-02-01", "2020-02-29", "2020-03-01"]),
                                  [np.nan, 100, 100, 101])
    np.testing.assert_array_equal(v0, sl.series_align_macro(dd, cpi, lag=1, lag_unit="month"))
    np.testing.assert_array_equal(an(v1, ["2020-02-13", "2020-02-14", "2020-03-13", "2020-03-14"]),
                                  [np.nan, 100, 100, 101])
    with pytest.raises(ValueError, match="release und lag nicht zusammen"):
        sl.series_align_macro(dd, cpi, release="release", lag=1)
    with pytest.raises(ValueError, match="release muss eine Spalte von macro"):
        sl.series_align_macro(dd, cpi, release="value")


def test_simulation_kalender_signale(capsys):
    tg = pd.date_range("2024-01-01", periods=15)
    A = [100, 101, 102, 103, 104, 104, 104, 105, 106, 107, 108, 108, 108, 108, 109.0]
    B = [50, 51, 51, 52, 53, 53, 53, 54, 55, 56, 57, 57, 57, 57, 58.0]
    d = pd.DataFrame({"date": tg, "A": A, "B": B})
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="bnh", share=0.5),
                            B=sl.asset_config(asset_class="etf", trading="bnh", share=0.5))
    frei = np.isin(tg.day, [6, 7, 12, 13, 14])
    r1 = sl.simulation(d, st)
    assert "5 Tage, an denen keine Anlage einen neuen Kurs hat" in capsys.readouterr().err
    r2 = sl.simulation(d[~frei].reset_index(drop=True), st)
    np.testing.assert_array_equal(np.asarray(r1["filled"], dtype=bool), frei)
    np.testing.assert_array_equal(r1["worth"], r2["worth"])
    assert r1["statistics"]["sharpe"] == r2["statistics"]["sharpe"]
    h = d[~frei].reset_index(drop=True)[["date", "A"]]
    h["kauf"] = [np.nan, np.nan, 1] + [0.0] * 7
    h["verk"] = 0.0
    ss = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="signal", signal_buy="kauf",
                                              signal_sell="verk"))
    capsys.readouterr()
    s1 = sl.simulation(h, ss, details=True)
    io = capsys.readouterr()
    assert "Spalte 'kauf': 2 Zeilen ohne Wert (NA) gelten als kein Signal (erste am 2024-01-01)" in io.err
    assert "am 2024-01-03" in io.out and "Kauf" in io.out and "am 2024-01-01" not in \
        "".join(z for z in io.out.splitlines() if "Kauf" in z)
    hl = h.copy()
    hl["kauf"] = [False, False, True] + [False] * 7
    hl["verk"] = False
    np.testing.assert_array_equal(s1["worth"], sl.simulation(hl, ss)["worth"])
    ka = pd.date_range("2024-08-19", "2024-09-13")
    wk = np.asarray(ka.dayofweek < 5)
    de = pd.DataFrame({"date": ka, "A": 100 * np.cumprod(np.where(wk, 1.01, 1.0)),
                       "B": 100 * np.cumprod(np.where(wk, 0.99, 1.0)), "e": ka == "2024-08-31"})
    rb = sl.rebalance_plan(event_col="e", event_mode="replace")
    capsys.readouterr()
    sl.simulation(de, st, rebalance=rb, details=True)
    out = capsys.readouterr().out
    tage = sorted({z.split(" am ")[-1] for z in out.splitlines() if z.startswith("Rebalancing:\t") and
                   ("Kauf" in z or "Verkauf" in z)})
    assert tage == ["2024-08-19", "2024-09-02"]


def test_pfade_kalender_der_daten(capsys):
    # Sollwerte wie tests/methodik/test-kalender.R (Pfade im Kalender der Daten, Hebelprodukte, Dividendenrendite)
    dd = pd.DataFrame({"date": pd.to_datetime(["2024-01-08", "2024-01-09", "2024-01-12", "2024-01-15"]), "r": 1.0})
    cfg = sl.bootstrap_config({"idx": "r"})
    b = sl.bootstrap(dd, cfg, method="raw", n=1, seed=1, progress=False)
    x1 = sl.bootstrap_data(b)
    assert "Kalender der Daten" in capsys.readouterr().err
    assert [str(z)[:10] for z in x1["date"]] == ["2000-01-03", "2000-01-04", "2000-01-07", "2000-01-10", "2000-01-11"]
    assert not np.asarray(x1.attrs["filled"]).any()
    b0 = sl.bootstrap(dd[["r"]], cfg, method="raw", n=1, seed=1, progress=False)
    assert [str(z)[:10] for z in sl.bootstrap_data(b0)["date"]] == ["2000-01-03", "2000-01-04", "2000-01-05",
                                                                     "2000-01-06", "2000-01-07"]
    dw = pd.DataFrame({"date": pd.date_range("2024-01-01", periods=11, freq="7D"), "r": 1.0})
    cl = sl.bootstrap_config({"idx": "r"}, letfs=[{"base": "idx", "leverage": 2, "finance": 0, "expense": 0.365}])
    bw = sl.bootstrap(dw, cl, method="raw", n=1, seed=2, progress=False)
    bo = sl.bootstrap(dw[["r"]], cl, method="raw", n=1, seed=2, progress=False)
    np.testing.assert_allclose(bw["paths"][0]["idx_l2"], 100 * (1 - 7e-5) ** np.arange(12), rtol=1e-13)
    np.testing.assert_allclose(bo["paths"][0]["idx_l2"], 100 * (1 - 1.4e-5) ** np.arange(12), rtol=1e-13)
    np.testing.assert_allclose(sl.index_total_return([100.0, 100, 100], yield_=2),
                               100 * (1 + 0.02 * 1.4 / 365.25) ** np.arange(3), rtol=1e-13)
    with pytest.raises(ValueError, match="weiter auseinander als frequency"):
        sl.withdrawal_paths(bw, column="idx", frequency="month",
                            dates=pd.date_range("2000-01-01", periods=12, freq="QS"))


def test_hebel_und_ppy(capsys):
    ka = pd.date_range("2024-01-01", periods=15)
    wk = np.asarray(ka.dayofweek < 5)
    d = pd.DataFrame({"date": ka, "idx": 100 * np.cumprod(np.where(wk & (np.arange(15) > 0), 1.001, 1.0))})
    l2 = sl.series_leverage(d, "idx", leverage=2, rate=2)
    assert l2[5] == l2[4]
    np.testing.assert_allclose(l2[7] / l2[4], 1 + 2 * 0.001 - 0.02 * 3 / 360, rtol=1e-14)
    rng = np.random.default_rng(7)
    x = 100 * np.cumprod(1 + rng.normal(0, 0.01, 300))
    a = sl.signal_volatility(x, n=20, threshold=15)
    bb = sl.signal_volatility(x, n=20, threshold=15, ppy=252)
    np.testing.assert_array_equal(np.asarray(a["buy"]), np.asarray(bb["buy"]))
    np.testing.assert_array_equal(sl.indicator_volatility(x, n=20), sl.indicator_volatility(x, n=20, ppy=252))


def test_lueckenregel(capsys):
    d = pd.DataFrame({"date": pd.to_datetime(["2020-01-31", "2020-02-29", "2020-03-31", "2020-04-30"]),
                      "A": [100, 110, 121, 133.1], "B": [100, 120, np.nan, np.nan]})
    pr = sl.portfolio_returns(d, {"x": {"A": 0.5, "B": 0.5}}, frequency="month")
    np.testing.assert_allclose(np.asarray(pr["x"] if hasattr(pr, "columns") else pr).ravel(), [1.15], rtol=1e-15)
    a = pd.DataFrame({"date": pd.to_datetime(["2020-01-01", "2020-01-11"]), "a": [1.0, 3.0]})
    b = pd.DataFrame({"date": pd.to_datetime(["2020-01-01", "2020-01-03", "2020-01-11"]), "b": [5.0, 6.0, 7.0]})
    al = sl.series_align(a=a, b=b, fill="linear", calendar="union")
    np.testing.assert_allclose(al.loc[al["date"] == pd.Timestamp("2020-01-03"), "a"], [1.4], rtol=1e-15)
    df = pd.DataFrame({"date": pd.date_range("2024-01-01", periods=6), "A": 100.0})
    fx = sl.series_convert_currency(df, "A", pd.DataFrame({"date": [df["date"][3]], "v": [2.0]}), suffix="_e")
    np.testing.assert_array_equal(fx["A_e"], [np.nan, np.nan, np.nan, 50, 50, 50])
    mm = sl.index_money_market(df, pd.DataFrame({"date": [df["date"][2]], "v": [3.6]}))
    np.testing.assert_allclose(mm, [np.nan, np.nan, 100, 100.01, 100 * 1.0001 ** 2, 100 * 1.0001 ** 3], rtol=1e-13)


def test_anleihe_und_pruefbericht(capsys):
    # Sollwerte wie tests/methodik/test-kalender.R (Herleitung dort)
    d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=731)})
    t = (d["date"] - d["date"][0]).dt.days.to_numpy(dtype=float)
    np.testing.assert_allclose(sl.index_bond(d, yield_=5, coupon_frequency=1), 100 * 1.05 ** (t / 365.25), rtol=1e-12)
    np.testing.assert_allclose(sl.index_bond(d, yield_=5, coupon_frequency=2), 100 * 1.025 ** (2 * t / 365.25),
                               rtol=1e-12)
    wt = np.asarray(d["date"].dt.dayofweek < 5)
    np.testing.assert_allclose(sl.index_bond(d[wt].reset_index(drop=True), yield_=5), 100 * 1.05 ** (t[wt] / 365.25),
                               rtol=1e-12)
    ck = pd.DataFrame({"date": pd.to_datetime(["2024-01-01", "2024-01-02", "2024-01-03", "2024-01-20", "2024-01-21",
                                               "2024-01-22", "2024-01-23"]),
                       "B": np.nan, "A": [100, 101, np.inf, 102, 103, -np.inf, 104.0]})
    ch = sl.series_check(ck, columns=["B", "A"])
    iss = ch["issues"]
    assert list(iss["type"]) == ["Kalenderlücke (Tage)", "Wert nicht endlich", "Wert nicht endlich"]
    np.testing.assert_array_equal(iss["value"].to_numpy(), [np.nan, np.inf, -np.inf])
    np.testing.assert_array_equal(iss["info"].to_numpy(), [17, np.nan, np.nan])
    st = ch["summary"]["start"].to_numpy()
    assert st.dtype.kind == "M" and np.isnat(st[0]) and str(st[1])[:10] == "2024-01-01"
    assert list(ch["summary"]["nonpositive"]) == [0, 0]


def test_laender_bootstrap_ziel(capsys):
    ye = lambda n: pd.date_range("2000-12-31", periods=n, freq="YE")  # noqa: E731
    ds = {"a": pd.DataFrame({"date": ye(5), "x": 100 * 1.1 ** np.arange(5)}),
          "b": pd.DataFrame({"date": ye(3), "x": 100 * 0.9 ** np.arange(3)})}
    p1 = sl.bootstrap_pooled(ds, "x", n=50, years=10, target=5, seed=3)
    p2 = sl.bootstrap_pooled(ds, "x", n=50, years=10, target=5, seed=3, country_weights=[1, 3])
    d2 = np.log(1.05) - (np.log(1.1) + 3 * np.log(0.9)) / 4
    np.testing.assert_allclose(np.unique(np.round(np.asarray(p1["returns"]), 12)),
                               np.sort([1.05 * np.sqrt(1.1 / 0.9), 1.05 * np.sqrt(0.9 / 1.1)]), rtol=1e-12)
    np.testing.assert_allclose(np.unique(np.round(np.asarray(p2["returns"]), 12)),
                               np.sort([1.1 * np.exp(d2), 0.9 * np.exp(d2)]), rtol=1e-12)


def test_episoden_nahtstellen(capsys):
    from simlev._gnu_bootstrap import _extract_returns
    from simlev._abh_dependence import _dep_returns
    d = pd.DataFrame({"date": pd.date_range("2024-01-01", periods=10), "A": 100.0 + np.arange(10),
                      "k": [1, 1, 1, 0, 0, 0, 1, 1, 1, 0]})
    s = sl.regime_subset(d, "k == 1")
    rd = _dep_returns(s, ["A"], frequency="day")
    assert "Nahtstellen dazwischen: 1" in capsys.readouterr().err
    np.testing.assert_allclose(rd["A"], np.log([101 / 100, 102 / 101, 107 / 106, 108 / 107]), rtol=1e-12)
    ex = _extract_returns(s, sl.bootstrap_config({"a": "A"}, input="prices"))
    np.testing.assert_allclose(np.asarray(ex["ret"]).ravel(), [101 / 100, 102 / 101, 107 / 106, 108 / 107], rtol=1e-15)
    m = pd.DataFrame({"date": pd.to_datetime(["2020-01-31", "2020-02-29", "2020-03-31", "2020-04-30", "2020-05-31",
                                              "2020-06-30"]),
                      "A": [100, 110, 120, 130, 140, 154.0], "k": [1, 1, 0, 0, 1, 1]})
    pr = sl.portfolio_returns(sl.regime_subset(m, "k == 1"), {"x": {"A": 1}}, frequency="month")
    np.testing.assert_allclose(np.asarray(pr["x"] if hasattr(pr, "columns") else pr).ravel(), [1.1, 1.1], rtol=1e-15)


def test_taktik_handelstage(capsys):
    import warnings
    kal = pd.date_range("2024-01-01", "2024-03-31")
    we = np.asarray(kal.dayofweek >= 5)
    kt = pd.DataFrame({"date": kal, "A": 100 * 1.001 ** np.cumsum(~we), "G": 100.0})
    roh = kt.copy()
    roh.loc[we, ["A", "G"]] = np.nan
    ht = kt[~we].reset_index(drop=True)

    def regel(d):
        return sl.tactical_rules(d, [{"when": np.asarray(d["date"] >= pd.Timestamp("2024-01-05")),
                                      "weights": {"A": 1}}], default={"G": 1})

    def ts(d):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return sl.tactical_simulation(d, regel(d), lag=2)
    r_k, r_r, r_h = ts(kt), ts(roh), ts(ht)
    assert str(r_k["tactical"]["events"][0])[:10] == "2024-01-09"
    assert np.asarray(r_r["worth"])[-1] == np.asarray(r_k["worth"])[-1] == np.asarray(r_h["worth"])[-1]
    rot = sl.tactical_rotation(kt, ["A"], safe="G", lookbacks=1)
    tage = [str(z)[:10] for z in np.asarray(rot["date"])[np.asarray(rot.attrs["decision_rows"]) - 1]]
    assert "2024-03-29" in tage
    e1 = pd.DataFrame({"date": pd.date_range("2024-01-02", periods=3), "A": [np.nan, 5, np.nan], "B": [6, 4, 6.0]})
    w1 = sl.tactical_rules(e1, [{"when": "B > mean(A)", "weights": {"B": 1}}], default={"A": 1})
    assert list(w1.attrs["regime"]) == [1, 0, 1]
    # Spalte vom Typ object mit None wie eine Zahlenspalte mit NA
    e2 = e1.copy()
    e2["A"] = np.array([None, 5.0, None], dtype=object)
    w2 = sl.tactical_rules(e2, [{"when": "B > mean(A)", "weights": {"B": 1}}], default={"A": 1})
    assert list(w2.attrs["regime"]) == [1, 0, 1]
    x = 100 * np.exp(np.cumsum(np.tile([0.01, -0.01], 15)))
    x[9] = np.nan
    with pytest.warns(UserWarning, match="2 Renditen fehlen"):
        sv = sl.signal_volatility(x, n=5, threshold=1000)
    keins = np.flatnonzero(~np.asarray(sv["buy"]) & ~np.asarray(sv["sell"])) + 1
    assert list(keins) == [1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15]
    k2 = sl.series_align(A=ht[["date", "A"]], calendar="day", fill="locf")
    k2["kauf"] = np.asarray(k2["date"] == pd.Timestamp("2024-01-06"))
    k2["verk"] = False
    k3 = k2.copy()
    k3["kauf"] = np.asarray(k3["date"] == pd.Timestamp("2024-01-08"))
    stg = sl.create_strategy(A=sl.asset_config(trading="signal", signal_buy="kauf", signal_sell="verk"))
    s_ohne = sl.simulation(k2, stg)
    s_ev = sl.simulation(sl.series_roles(k2, {"kauf": "ereignis"}), stg)
    s_mo = sl.simulation(k3, stg)
    assert float(np.asarray(s_ohne["buys"]).ravel()[0]) == 0
    np.testing.assert_array_equal(np.asarray(s_ev["worth"]), np.asarray(s_mo["worth"]))
    wv = regel(kt[kt["date"] >= pd.Timestamp("2024-01-10")].reset_index(drop=True))
    with pytest.warns(UserWarning, match="Zeilen von data liegen vor dem ersten Datum der Gewichte"):
        sl.tactical_simulation(kt, wv)

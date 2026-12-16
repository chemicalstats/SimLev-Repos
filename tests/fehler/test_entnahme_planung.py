"""Entnahme und Planung in Python: Basiszins vom Jahresanfang, hebeler im letzten Planjahr, ce_spending gescheiterter
Pfade, nominale Beträge, Zielplanung mit späten Entnahmen, Knock-out im Hebelvergleich, ganze Bausteine als
Listenelement im Raster von sensitivity_grid (seit 1.7.1), einzelner Baustein und Bausteinspalte als Kurztext
(seit 1.7.1), gleiche Gewichte in
withdrawal_max_rate, Liquidation im Sparplan-Vergleich, Lots mit negativem Geldrest und Druck der Entnahme (Gegenstück
zu tests/methodik/test-entnahme-planung.R; Sollwerte und Herleitungen dort)."""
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


def _konst(rate):
    return sl.withdrawal_rule(type="constant", rate=rate)


def test_basiszins_jahresanfang():
    R = np.full((12, 1), 1.005)
    inc = [{"start": 1, "amount": 1e6}]

    def sim(B):
        r, _, _ = _mit(sl.withdrawal_simulation, R, rule=_konst(4), start_value=1e6, frequency="month",
                       tax=sl.tax_profile(), base_rate=np.asarray(B, dtype=float).reshape(12, 1), income=inc)
        return float(r["paths"]["taxes"].iloc[0])
    assert sim([2] + [5] * 11) == pytest.approx(2321.0, rel=1e-12)
    assert sim([2] * 12) == pytest.approx(2321.0, rel=1e-12)
    assert sim([5] + [2] * 11) == pytest.approx(6198.125, rel=1e-12)


def test_hebeler_letztes_jahr():
    r, _, _ = _mit(sl.withdrawal_simulation, np.array([[1.0], [0.5], [1.0]]),
                   rule=sl.withdrawal_rule(type="hebeler", exp_return=0, smoothing=75), start_value=100)
    np.testing.assert_allclose(np.ravel(r["planned"]), [100 / 3, 100 / 3, 100 / 6], rtol=1e-14)
    assert bool(r["paths"]["success"].iloc[0]) and float(r["paths"]["terminal_real"].iloc[0]) == 0.0


def test_ce_na_gescheitert():
    R = np.array([[1, 2], [1, 2], [1, 2.0]])
    r, err, _ = _mit(sl.withdrawal_simulation, R, rule=_konst(50), start_value=100)
    assert r["paths"]["success"].tolist() == [False, True]
    ce = r["paths"]["ce_spending"].to_numpy(dtype=float)
    assert np.isnan(ce[0]) and ce[1] == 50.0
    assert err.count("ce_spending") == 1


def test_nominal_hinweis():
    R = np.array([[1.05], [0.97], [1.08], [1.02]])
    a, ea, _ = _mit(sl.withdrawal_simulation, R, rule=_konst(4), start_value=1000)
    b, eb, _ = _mit(sl.withdrawal_simulation, R, rule=_konst(4), start_value=1000, inflation=2)
    assert "nominal" in ea and "nominal" not in eb
    assert a["nominal"] is True and b["nominal"] is False
    assert "nominal (inflation = 0)" in a.format() and "real, in Startkaufkraft" in b.format()


def test_planning_goal_spaete_entnahmen():
    cf = [12000.0] * 30 + [-60000.0] * 30
    a, _, wa = _mit(sl.planning_goal, np.array([[1.05]]), 10000, 0, 60, contributions=cf, n_grid=301, n_sim=100, seed=1)
    assert a["probability"] == 0.0 and a["probability_dp"] < 1e-3 and float(a["static"].iloc[0]) < 1e-3
    assert float(a["grid"][-1]) == pytest.approx(20 * 30 * 60000, rel=1e-14)
    assert "Szenariozeilen" in wa
    b, _, _ = _mit(sl.planning_goal, np.array([[1.06]]), 10000, 0, 60, contributions=cf, n_grid=301, n_sim=100, seed=1)
    assert b["probability"] == 1.0 and b["probability_dp"] > 1 - 1e-3
    R = np.exp(np.random.default_rng(3).normal(0.03, 0.1, (150, 2)))
    p, _, wp = _mit(sl.planning_goal, R, 100, 150, 5, contributions=10, n_grid=41, n_sim=200, seed=2)
    assert float(p["grid"][-1]) == pytest.approx(3000, rel=1e-14) and "Szenariozeilen" not in wp
    assert "Simulationsfehler" in p.format()


def test_hebel_knockout_und_rand():
    rng = np.random.default_rng(11)
    n = 700
    r = rng.normal(3e-4, 0.01, n)
    r[349] = -0.45
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n, freq="D"), "idx": 100 * np.cumprod(1 + r)})
    a, _, w = _mit(sl.sensitivity_leverage, d, "idx", leverages=[1.0, 2.0, 3.0, 4.0], cores=1)
    assert a["knockout"].tolist() == [False, False, True, True]
    assert a["cagr"].tolist()[2:] == [-1.0, -1.0]
    assert float(a.attrs["optimal"]["cagr"]) in (1.0, 2.0) and "Knock-out" in w
    d2 = pd.DataFrame({"date": d["date"], "idx": 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))})
    b, eb, _ = _mit(sl.sensitivity_leverage, d2, "idx", leverages=[1.0, 1.5, 2.0], rate=3, cores=1)
    assert float(b.attrs["optimal"]["sharpe"]) == 1.0 and "am Rand des Rasters" in eb


def test_raster_ganze_bausteine_als_liste():
    n = 500
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n, freq="D"),
                      "A": 100 * np.cumprod(1 + 5e-4 + 0.01 * np.sin(np.arange(1, n + 1) * 0.913))})
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="bnh"))

    def gr(g):
        return _mit(sl.sensitivity_grid, d, st, g, sim_args={"liquidate": True}, cores=1)[0]

    def spalte(k, v):
        return pd.DataFrame({k: pd.Series(list(v), dtype=object)})

    def gleich(a, b, k):
        assert list(a.columns) == list(b.columns) and list(a[k]) == list(b[k])
        for c in a.columns:
            if c != k:
                np.testing.assert_array_equal(a[c].to_numpy(), b[c].to_numpy())
    tp = [sl.tax_profile(), sl.tax_profile(church_tax=9)]
    a = gr({"tax": tp})
    gleich(a, gr(spalte("tax", tp)), "tax")
    assert a["cagr"].iloc[0] > a["cagr"].iloc[1]
    sc = [None, sl.sim_costs(order_fee=5)]
    b = gr({"costs": sc})
    gleich(b, gr(spalte("costs", sc)), "costs")
    assert b["cagr"].iloc[0] == gr({"liquidate": [True]})["cagr"].iloc[0]
    for g in ({"tax": [sl.sim_costs()]}, spalte("tax", [sl.sim_costs()])):
        with pytest.raises(ValueError, match=r"tax muss NULL oder ein Objekt aus tax_profile\(\) sein"):
            gr(g)
    with pytest.raises(ValueError, match=r"sensitivity_grid: Leeres Raster\."):   # wie bisher
        gr({"tax": []})


def test_raster_einzelner_baustein_und_kurztext():
    n = 500
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n, freq="D"),
                      "A": 100 * np.cumprod(1 + 5e-4 + 0.01 * np.sin(np.arange(1, n + 1) * 0.913)),
                      "sig": np.arange(1, n + 1) % 90 == 0})
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="bnh"))

    def gr(g):
        return _mit(sl.sensitivity_grid, d, st, g, sim_args={"liquidate": True}, cores=1)[0]
    # Liste einfacher Werte mit fehlendem Element: Text "NA" (Sollwert wörtlich wie in R und Julia)
    assert list(gr({"splits.thresh": [[20, 500], None]})["splits.thresh"]) == ["20/500", "NA"]
    assert list(gr({"splits.thresh": [[20, 500], float("nan")]})["splits.thresh"]) == ["20/500", "NA"]
    bs = {
        "costs": [None, sl.sim_costs(), sl.sim_costs(order_fee=5), sl.sim_costs(order_fee=5, dca_fee=0)],
        "dca": [None, sl.dca_plan(100, 1), sl.dca_plan(100, 1, unit="quarter"), sl.dca_plan(100, 1, days=[1, 15], skip=True)],
        "rebalance": [None, sl.rebalance_plan(), sl.rebalance_plan(unit="year"), sl.rebalance_plan(thresh=2.5, event_col="sig")],
        "splits": [None, sl.split_rule([20, 500]), sl.split_rule([1 / 3, 1e15])],
        "tax": [None, sl.tax_profile(), sl.tax_profile(church_tax=9),
                sl.tax_profile(base_rate=-0.5, harvest=sl.harvest_rule(loss_pot=False))],
    }
    soll = {
        "costs": ["", "sim_costs()", "sim_costs(order_fee=5)", "sim_costs(order_fee=5, dca_fee=0)"],
        "dca": ["", "dca_plan(value=100, span=1)", "dca_plan(value=100, span=1, unit=\"quarter\")",
                "dca_plan(value=100, span=1, days=c(1, 15), skip=TRUE)"],
        "rebalance": ["", "rebalance_plan()", "rebalance_plan(unit=\"year\")", "rebalance_plan(thresh=2.5, event_col=\"sig\")"],
        "splits": ["", "split_rule(thresh=c(20, 500))", "split_rule(thresh=c(0.333333333333333, 1e+15))"],
        "tax": ["", "tax_profile()", "tax_profile(church_tax=9)",
                "tax_profile(base_rate=-0.5, harvest=harvest_rule(loss_pot=FALSE))"],
    }
    for k, v in bs.items():
        g = gr({k: v})
        assert list(g[k]) == soll[k]
        assert list(gr(pd.DataFrame({k: pd.Series(v, dtype=object)}))[k]) == soll[k]   # Tabellenform gleich
        e = gr({k: v[2]})                                                               # einzelner Baustein ohne Liste
        e1 = gr({k: [v[2]]})
        assert list(e.columns) == list(e1.columns) == list(g.columns)
        for c in e.columns:
            np.testing.assert_array_equal(e[c].to_numpy(), e1[c].to_numpy())
            np.testing.assert_array_equal(e[c].to_numpy(), g[c].to_numpy()[2:3])
        assert list(e[k]) == [soll[k][2]]
    m = gr({"tax": sl.tax_profile(income=sl.income_rate(42)), "start_value": [1000, 2000]})
    assert list(m["tax"]) == ["tax_profile(income=income_rate(marginal_rate=42))"] * 2
    assert list(m["start_value"]) == [1000, 2000]


def test_max_rate_gleiche_gewichte():
    g = 1 + np.linspace(0, 0.038, 20)
    n = 25
    R = np.tile(g, (n, 1))
    pwr = 100 / np.array([np.sum(z ** -np.arange(n)) for z in g])
    w0, _, _ = _mit(sl.withdrawal_max_rate, R, success=0.95)
    x = {"returns": R, "inflation": np.ones((n, 20)), "frequency": "year", "weights": np.full(20, 0.1)}
    from simlev._ent_withdrawal import WithdrawalPaths
    w1, _, _ = _mit(sl.withdrawal_max_rate, WithdrawalPaths(list(x.items())), success=0.95)
    assert float(w0) == pytest.approx(np.sort(pwr)[1], abs=0.005)
    assert float(w1) == float(w0)


def test_lumpsum_liquidation_einmal():
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", "2018-12-31", freq="D")})
    d["A"] = 100 * 1.0003 ** np.arange(len(d))
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf", trading="bnh"))
    sa = {"liquidate": True, "costs": sl.sim_costs(order_fee=5)}
    a, _, _ = _mit(sl.planning_lumpsum_vs_dca, d, st, amount=10000, months=1, horizon=1, sim_args=sa)
    assert float(np.max(np.abs(a["advantage"].to_numpy(dtype=float)))) < 1e-12 and not a["exact"].any()


def test_lots_negativer_rest():
    def lots(nl, u, p, v, wv, sv):
        from simlev import _ent_withdrawal_core as wc
        return wc.wd_lots(nl, u, p, v, wv, sv, 1e-12)
    _, n, ba, vp, _ = lots([2], [10, 5], [1, 2], [0.5, 0], [20], 18)
    np.testing.assert_allclose(n, [34 / 3, 20 / 3], rtol=1e-14)
    np.testing.assert_allclose(ba, [8.5, 10], rtol=1e-14)
    np.testing.assert_allclose(vp, [0.425, 0], rtol=1e-14)
    _, n, ba, _, g = lots([1, 2], [1, 2, 1], [1, 1, 1], [0, 0, 0], [5, 15], 10)
    np.testing.assert_allclose(n, [5, 5], rtol=1e-14)
    assert list(g) == [0, 1]


def test_druck_entnahme():
    R = np.exp(np.random.default_rng(7).normal(0.04, 0.12, (25, 40)))
    a, _, _ = _mit(sl.withdrawal_simulation, R, rule=_konst(4), start_value=1000, inflation=2)
    s = a.summary()
    assert list(s["spending_by_year"].index) == ["Jahr 1", "Jahr 10", "Jahr 20", "Jahr 25"]
    assert "Entnahme Jahr 1" not in a.format()
    assert "q02.5" in a.summary(probs=[0.025, 0.5, 0.975]).format()
    with pytest.raises(Exception):
        a.summary(probs=[1.5])
    Rq = np.exp(np.random.default_rng(8).normal(0.01, 0.06, (80, 10)))
    q, _, _ = _mit(sl.withdrawal_simulation, Rq, rule=_konst(4), start_value=1000, frequency="quarter", inflation=2,
                   horizon=sl.withdrawal_horizon(type="fixed", years=15))
    sq, _, wq = _mit(q.summary)
    assert np.isnan(float(sq["swr"])) and wq == ""
    assert "nicht verfügbar" in sq.format()
    o, _, _ = _mit(sl.withdrawal_simulation, np.ones((24, 1)), rule=sl.withdrawal_rule(type="one_over_n"),
                   start_value=1e6, frequency="month")
    assert float(o["paths"]["terminal_real"].iloc[0]) == 0.0

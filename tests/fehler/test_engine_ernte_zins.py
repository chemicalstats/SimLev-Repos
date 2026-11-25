"""Engine in Python (Gegenstück zu tests/methodik/test-engine-ernte-zins.R; Sollwerte und Herleitungen dort):
Ernte nur, wenn die Steuerersparnis Spread und Gebühren übersteigt, nicht allein gegen den Verlusttopf, anteilig im
Tages-Batch, vorgezogen ohne Handelstag bis zum 30.12.; Steuer auf Zinsen aus cash_rate; Vergleich Einmalanlage/Sparplan
(Starttermine, liquidate, cash_rate)."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl

TAGE = pd.date_range("2024-01-01", "2024-08-31")
KURS = np.where(TAGE < pd.Timestamp("2024-06-03"), 100.0, 110.0)
ZERT = sl.create_strategy(A=sl.asset_config(asset_class="certificate"))


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return f(*a, **k)


def _ernte(cc=True, **kw):
    return sl.tax_profile(harvest=sl.harvest_rule(day="06-03", cost_check=cc), **kw)


def test_ernte_ordergebuehr():
    d = pd.DataFrame({"date": TAGE, "A": KURS})
    lauf = lambda f, tax: _still(sl.simulation, d, ZERT, start_value=10000, costs=sl.sim_costs(order_fee=f), tax=tax)
    a, b, b0, c = lauf(100, _ernte()), lauf(110, _ernte()), lauf(110, sl.tax_profile()), lauf(110, _ernte(False))
    assert a["worth"][-1] == pytest.approx(10690, rel=1e-12)
    assert a["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(790, rel=1e-12)
    assert b["worth"][-1] == pytest.approx(10879, rel=1e-12)
    assert np.array_equal(np.asarray(b["worth"]), np.asarray(b0["worth"]))
    assert c["worth"][-1] == pytest.approx(10659, rel=1e-12)


def test_ernte_spread():
    d = pd.DataFrame({"date": TAGE, "A": KURS})
    sp = lambda s: _still(sl.simulation, d, sl.create_strategy(A=sl.asset_config(asset_class="certificate", spread=s)),
                          start_value=10000, tax=_ernte())
    u1, u2 = 10000 / 100.5, 10000 / 101
    a, b = sp(1), sp(2)
    assert a["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(u1 * (110 * 0.995 - 100.5), rel=1e-12)
    assert b["tax_report"]["sparer_pauschbetrag_used"] == 0
    assert b["worth"][-1] == pytest.approx(110 * u2, rel=1e-12)


def test_ernte_tages_batch_und_verlusttopf():
    d = pd.DataFrame({"date": TAGE, "A": KURS, "B": KURS})
    st = lambda x, y: sl.create_strategy(**{x: sl.asset_config(asset_class="certificate", share=0.5),
                                            y: sl.asset_config(asset_class="certificate", share=0.5)})
    a = _still(sl.simulation, d, st("A", "B"), start_value=20000, tax=_ernte())
    b = _still(sl.simulation, d, st("B", "A"), start_value=20000, tax=_ernte())
    assert a["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(1000, rel=1e-9)
    assert np.array_equal(np.asarray(a["worth"]), np.asarray(b["worth"]))
    v = pd.DataFrame({"date": TAGE, "A": np.where(TAGE < pd.Timestamp("2024-03-01"), 100.0, 80.0),
                      "B": np.where(TAGE < pd.Timestamp("2024-06-03"), 100.0, 150.0),
                      "k": TAGE == TAGE[0], "v": TAGE == pd.Timestamp("2024-03-01")})
    s2 = sl.create_strategy(A=sl.asset_config(asset_class="certificate", trading="signal", share=0.5, signal_buy="k",
                                              signal_sell="v"), B=sl.asset_config(asset_class="certificate", share=0.5))
    r0 = _still(sl.simulation, v, s2, start_value=10000, tax=_ernte(sparer_pauschbetrag=0))
    r1 = _still(sl.simulation, v, s2, start_value=10000, tax=_ernte(sparer_pauschbetrag=1000))
    assert r0["tax_report"]["loss_carryforward_capital"] == pytest.approx(1000, rel=1e-12)
    assert r1["tax_report"]["loss_carryforward_capital"] == pytest.approx(0, abs=1e-9)
    assert r1["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(1000, rel=1e-9)


def test_ernte_vorgezogen():
    dd = pd.date_range("2023-11-01", "2024-01-10")
    aus = (dd >= pd.Timestamp("2023-12-28")) & (dd <= pd.Timestamp("2023-12-31"))
    d = pd.DataFrame({"date": dd[~aus], "A": 100 + np.arange(len(dd))[~aus] * 0.5})
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings():
        warnings.simplefilter("ignore")
        r = sl.simulation(d, ZERT, start_value=10000, tax=sl.tax_profile(harvest=sl.harvest_rule(day="12-28")))
    assert r["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(1000, rel=1e-9)
    assert "an 1 Tagen zog eine Anlage ihre Ernte" in err.getvalue() and "erstmals am 2023-12-27" in err.getvalue()
    assert [str(x)[:10] for x in r["harvest_days"]] == ["2023-12-27"]


def test_steuer_auf_zinsen():
    d = pd.DataFrame({"date": pd.date_range("2024-01-01", "2025-03-31")})
    d["A"] = 100 + np.arange(len(d)) * 1e-6
    d["k"] = False
    d["v"] = False
    st = sl.create_strategy(A=sl.asset_config(asset_class="certificate", trading="signal", signal_buy="k", signal_sell="v"))
    r = _still(sl.simulation, d, st, start_value=100000, cash_rate=3, tax=sl.tax_profile())
    g = 1.03 ** (1 / 365.25)
    z1 = 100000 * (g ** 365 - 1)
    s1 = 0.26375 * (z1 - 1000)
    m1 = 100000 * g ** 365 - s1
    assert r["tax_report"]["total_taxes_paid"] == pytest.approx(s1, rel=1e-12)
    assert r["worth"][-1] == pytest.approx(m1 * g ** 90, rel=1e-12)
    assert r["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(1000 + m1 * (g ** 90 - 1), rel=1e-12)


def test_planning_starttermine_liquidate_cash_rate():
    d = pd.DataFrame({"date": pd.date_range("2015-01-01", "2019-12-31")})
    d["A"] = 100 + np.arange(len(d)) * 0.02
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf"))
    w = d[~d["date"].dt.dayofweek.isin([5, 6])].reset_index(drop=True)
    c1 = _still(sl.planning_lumpsum_vs_dca, w, st, amount=12000, months=12, horizon=3, step=1)
    assert len(c1) == 25 and str(c1["start"][4])[:10] == "2015-05-01"
    a = _still(sl.planning_lumpsum_vs_dca, d, st, amount=12000, months=12, horizon=3, step=6)
    b = _still(sl.planning_lumpsum_vs_dca, d, st, amount=12000, months=12, horizon=3, step=6, sim_args={"liquidate": True})
    assert bool(np.all(b["exact"])) and np.array_equal(np.asarray(a["dca"]), np.asarray(b["dca"]))
    z = _still(sl.planning_lumpsum_vs_dca, d, st, amount=2000, months=2, horizon=1, step=12, cash_rate=3)
    # Rate 1000 am 01.01.2015 (Kurs 100), 1000 warten 31 Tage: W = 1000 (g^31 - 1), zweite Rate 1000 + W am 01.02.
    # (Kurs 100 + 31 * 0,02); Endwert (1000 / 100 + (1000 + W) / 100,62) * Kurs am 31.12.2015 (100 + 364 * 0,02)
    g = 1.03 ** (1 / 365.25)
    wz = 1000 * (g ** 31 - 1)
    assert z["dca"][0] == pytest.approx((1000 / 100 + (1000 + wz) / (100 + 31 * 0.02)) * (100 + 364 * 0.02), rel=1e-12)

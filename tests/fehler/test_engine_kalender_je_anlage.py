"""Engine in Python (Gegenstück zu tests/methodik/test-engine-kalender-je-anlage.R; Sollwerte und Herleitungen dort):
Termine je Anlage an ihrem eigenen Handelstag (Sparplan, Rebalancing mit wartendem Käufer bzw. Verkäufer, Ernte),
Geldzins auf Geld im Depot (cash_rate)."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl

TAGE = pd.to_datetime(["2024-04-29", "2024-04-30", "2024-05-01", "2024-05-02", "2024-05-03"])


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return f(*a, **k)


def _lauf(a, b, st=None, **kw):
    st = st or sl.create_strategy(A=sl.asset_config(share=0.5), B=sl.asset_config(share=0.5))
    return _still(sl.simulation, pd.DataFrame({"date": TAGE, "A": a, "B": b}), st, start_value=10000, **kw)


def _zeile(r, datum):
    d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
    return int(np.flatnonzero(d == pd.Timestamp(datum).date())[0])


def test_sparplan_wartet():
    r = _lauf([100.0] * 5, [100, 100, np.nan, 80, 80], dca=sl.dca_plan(value=1000, span=1, unit="month"))
    assert r["worth"][-1] == pytest.approx(10000, rel=1e-12)
    assert r["report"]["B"]["money"][_zeile(r, "2024-05-01")] == pytest.approx(500, rel=1e-12)
    assert r["report"]["B"]["worth"][_zeile(r, "2024-05-02")] == pytest.approx(56.25 * 80, rel=1e-12)
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        sl.simulation(pd.DataFrame({"date": TAGE, "A": [100.0] * 5, "B": [100, 100, np.nan, 80, 80]}),
                      sl.create_strategy(A=sl.asset_config(share=0.5), B=sl.asset_config(share=0.5)),
                      dca=sl.dca_plan(value=1000, span=1, unit="month"))
    assert "an 1 Tagen fielen Termine" in err.getvalue() and "erstmals am 2024-05-01" in err.getvalue()


def test_rebalancing_wartet():
    r = _lauf([100, 100, 120, 120, 120], [100, 100, np.nan, 125, 125], rebalance=sl.rebalance_plan(unit="month"))
    assert r["worth"][-1] == pytest.approx(12250, rel=1e-12)
    s = _lauf([100, 120, np.nan, 132, 132], [100.0] * 5, rebalance=sl.rebalance_plan(unit="month"))
    assert s["worth"][-1] == pytest.approx(11600, rel=1e-12)
    assert s["report"]["A"]["worth"][_zeile(s, "2024-05-02")] == pytest.approx(6100, rel=1e-12)


def test_ernte_wartet():
    st = sl.create_strategy(A=sl.asset_config(asset_class="certificate", share=0.5),
                            B=sl.asset_config(asset_class="certificate", share=0.5))
    r = _lauf([100.0] * 5, [100, 110, np.nan, 120, 120], st=st,
              tax=sl.tax_profile(harvest=sl.harvest_rule(day="05-01")))
    assert r["tax_report"]["sparer_pauschbetrag_used"] == pytest.approx(1000, rel=1e-12)
    assert r["tax_report"]["total_taxes_paid"] == pytest.approx(0, abs=1e-12)


def test_geldzins():
    d = pd.DataFrame({"date": pd.date_range("2024-01-01", "2025-01-01", freq="D")})
    d["A"] = 100 * 1.0002 ** np.arange(len(d))
    d["kauf"] = False
    d["verkauf"] = False
    st = sl.create_strategy(A=sl.asset_config(share=1, trading="signal", signal_buy="kauf", signal_sell="verkauf"))
    assert _still(sl.simulation, d, st, cash_rate=3)["worth"][-1] == pytest.approx(10000 * 1.03 ** (366 / 365.25),
                                                                                  rel=1e-13)
    a = _still(sl.simulation, d, st)
    b = _still(sl.simulation, d, st, cash_rate=0)
    assert np.array_equal(np.asarray(a["worth"]), np.asarray(b["worth"]))
    g = 1.03 ** (1 / 365.25)
    s = _lauf([100.0] * 5, [100, 100, np.nan, 80, 80], dca=sl.dca_plan(value=1000, span=1, unit="month"), cash_rate=3)
    assert s["worth"][-1] == pytest.approx(10000 + 500 * (g - 1), rel=1e-13)
    with pytest.raises(ValueError, match="cash_rate"):
        sl.simulation(d, st, cash_rate=-100)

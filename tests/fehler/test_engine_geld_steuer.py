"""Engine in Python (Gegenstück zu tests/methodik/test-engine-geld-steuer.R; Sollwerte und Herleitungen dort):
Verkaufsziel des Rebalancings mit Steuer als Fixpunkt, Tages-Batch der Verkäufe, Erstattung nur an gestartete Anlagen,
Kauf- und Verkaufssignal am selben Tag, Grundlage der Drawdowns, eigener Steuersatz über einen Pfad; dazu die
Steuerbuchungen ab der zweiten je Anlage in trades (Vorabpauschale zweier Jahre)."""
import contextlib
import io
import warnings

import numpy as np
import pandas as pd
import pytest

import simlev as sl

R_SATZ = 0.26375


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return f(*a, **k)


def _zeile(r, datum):
    d = pd.to_datetime(pd.Series(r["dates"])).dt.date.to_numpy()
    return int(np.flatnonzero(d == pd.Timestamp(datum).date())[0])


def test_fixpunkt_rebalancing():
    d = pd.DataFrame({"date": pd.bdate_range("2021-01-04", periods=40)})
    d["A"] = np.r_[np.full(20, 100.0), np.full(20, 200.0)]
    d["B"] = 100.0
    d["ev"] = np.arange(40) == 30
    for tfs in (0.0, 30.0):
        st = sl.create_strategy(A=sl.asset_config(share=0.5, partial_exemption=tfs), B=sl.asset_config(share=0.5))
        r = _still(sl.simulation, d, st, rebalance=sl.rebalance_plan(event_col="ev", event_mode="replace", skip=True),
                   tax=sl.tax_profile(sparer_pauschbetrag=0, base_rate=0))
        k = R_SATZ * (1 - tfs / 100) / 2
        V = (15000 - 10000 * k) / (1 - k / 2)
        z = _zeile(r, d["date"][30])
        assert r["report"]["A"]["total"][z] == pytest.approx(V / 2, rel=1e-12)
        assert r["report"]["B"]["total"][z] == pytest.approx(V / 2, rel=1e-12)
        assert r["tax_report"]["total_taxes_paid"] == pytest.approx(15000 - V, rel=1e-12)


@pytest.mark.parametrize("ordnung", [("A", "B"), ("B", "A")])
def test_tages_batch(ordnung):
    d = pd.DataFrame({"date": pd.bdate_range("2021-03-01", periods=6)})
    d["A"] = [100.0] * 5 + [125.0]
    d["B"] = [100.0] * 5 + [115.0]
    st = sl.create_strategy(**{a: sl.asset_config(share=0.5) for a in ordnung})
    r = _still(sl.simulation, d[["date", *ordnung]], st, start_value=20000, liquidate=True,
               tax=sl.tax_profile(base_rate=0))
    X = R_SATZ * 3000
    assert r["tax_report"]["total_taxes_paid"] == pytest.approx(X, rel=1e-12)
    assert r["report"]["A"]["total"][-1] == pytest.approx(12500 - X * 2500 / 4000, rel=1e-12)
    assert r["report"]["B"]["total"][-1] == pytest.approx(11500 - X * 1500 / 4000, rel=1e-12)


def test_erstattung_gestartete():
    d = pd.DataFrame({"date": pd.to_datetime(["2021-01-04", "2021-03-01", "2021-05-03", "2021-07-01", "2021-09-01",
                                              "2021-11-01", "2022-01-03", "2022-02-01", "2022-03-01", "2022-04-01"])})
    d["A"] = [100.0, 100, 130, 130, 100, 100, 100, 100, 100, 100]
    d["B"] = 100.0
    d["k"] = np.isin(np.arange(10), [0, 3])
    d["v"] = np.isin(np.arange(10), [2, 4])
    st = sl.create_strategy(A=sl.asset_config(share=0.5, trading="signal", signal_buy="k", signal_sell="v"),
                            B=sl.asset_config(share=0.5, start="2022-03-01"))
    r = _still(sl.simulation, d, st, tax=sl.tax_profile(base_rate=0))
    nach = (13000 - R_SATZ * 2000) / 130 * 100
    assert r["report"]["A"]["money"][_zeile(r, "2022-01-03")] == pytest.approx(nach + R_SATZ * 2000, rel=1e-12)
    assert r["report"]["B"]["money"][_zeile(r, "2022-02-01")] == 0.0
    assert r["tax_report"]["total_taxes_paid"] == 0.0


def test_doppelsignal(capsys):
    d = pd.DataFrame({"date": pd.bdate_range("2021-03-01", periods=16)})
    d["A"] = 100.0
    i = np.arange(1, 17)
    d["k"] = np.isin(i, [2, 4, 5, 6, 12, 13])
    d["v"] = np.isin(i, [9, 4, 5, 6, 12, 13])
    st = sl.create_strategy(A=sl.asset_config(trading="signal", signal_buy="k", signal_sell="v", spread=1))
    r = sl.simulation(d, st)
    assert r["worth"][-1] == pytest.approx(10000 * 99.5 / 100.5, rel=1e-12)
    err = capsys.readouterr().err
    assert "an 5 Tagen waren Kauf- und Verkaufssignal" in err and str(d["date"][3].date()) in err


def test_drawdown_grundlage():
    d = pd.DataFrame({"date": pd.to_datetime(["2021-01-29", "2021-02-01", "2021-02-02"]), "A": [100.0, 50.0, 100.0]})
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf"))

    def dd(r):
        tage = pd.to_datetime(pd.Series(r["dates"])).isin(d["date"]).to_numpy()
        return np.asarray(r["drawdowns"])[tage]
    np.testing.assert_allclose(dd(sl.simulation(d, st, dca=sl.dca_plan(1000, 1, skip=True))), [0, 0.5, 0], atol=1e-15)
    np.testing.assert_allclose(dd(sl.simulation(d, st, dca=sl.dca_plan(1000, 1, skip=True, drawdown="worth"))),
                               [0, 0.4, 0], atol=1e-15)
    np.testing.assert_allclose(dd(sl.simulation(d, st)), [0, 0.5, 0], atol=1e-15)
    with pytest.raises(Exception, match="drawdown"):
        sl.dca_plan(1000, 1, drawdown="x")


def test_pfad_eigener_satz():
    d = pd.DataFrame({"date": pd.bdate_range("2021-01-04", periods=30)})
    d["A"] = 100.0
    st = sl.create_strategy(A=sl.asset_config(asset_class="etf"))
    ps = _still(sl.param_search, d, space={"tax.church_tax": [0, 9]}, strategy=st,
                sim_args={"tax": sl.tax_profile(rate=20, base_rate=0)}, cores=1)
    err = list(ps["results"]["error"])
    assert pd.isna(err[0]) and "rate und church_tax" in str(err[1])


def test_steuerbuchungen_zwei_jahre():
    # 100 Stück zu 100 am 27.12.2021; Kurs 110 ab 31.12.2021, 121 ab 30.12.2022; Basiszins 2,5 %, kein Pauschbetrag.
    # VP 2021 = 1,75 * 100 / 12 (Erwerb im Dezember, § 18 Abs. 2 InvStG); Zwangsverkauf am 03.01.2022:
    # n = r VP / (110 - r (10 - 1,75 / 12)). VP 2022 = min(0,7 * 2,5 % * 110, 11) * (100 - n) = 1,925 (100 - n).
    d = pd.DataFrame({"date": pd.bdate_range("2021-12-27", periods=560)})
    d["A"] = np.where(d["date"] < "2021-12-31", 100.0, np.where(d["date"] < "2022-12-30", 110.0, 121.0))
    r = _still(sl.simulation, d, sl.create_strategy(A=sl.asset_config(asset_class="etf")),
               tax=sl.tax_profile(sparer_pauschbetrag=0, base_rate=2.5))
    t = r.trades["A"]["taxes"]
    vp1 = 175 / 12
    n1 = vp1 * R_SATZ / (110 - R_SATZ * (10 - 1.75 / 12))
    vp2 = 1.925 * (100 - n1)
    assert len(t) == 2
    assert t[0]["flat_rate_gross"] == pytest.approx(vp1, rel=1e-12)
    assert t[1]["flat_rate_gross"] == pytest.approx(vp2, rel=1e-12)
    assert t[1]["flat_rate_taxable"] == pytest.approx(vp2, rel=1e-12)
    assert t[1]["taxes_paid"] == pytest.approx(vp2 * R_SATZ, rel=1e-12)
    assert t[1]["event_type"] == "Vorabpauschale"

"""Entnahmephase in Python, Stellen mit Sollwerten von Hand: Median in der Prüfung von withdrawal_perfect_rate,
Annuitätenfaktor für Renditen nahe 0 (vpw), abw mit Zielvermögen, Abrechnung der Vorabpauschale am Pfadende bei nicht
voll bezahlter Vorauszahlung, Tarifweg mit fälligem Saldo bei wertlosem Depot. Nur von Hand gesetzte Daten."""
import contextlib
import io
import math
import warnings

import numpy as np
import pytest

import simlev as sl

TAU = 0.26375              # Abgeltungsteuer mit Soli (Standard von tax_profile)


def _mit(f, *a, **k):
    err = io.StringIO()
    with contextlib.redirect_stderr(err), warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        r = f(*a, **k)
    return r, err.getvalue(), " ".join(str(x.message) for x in w)


def _pmt_due(r, n):
    """Vorschüssiger Annuitätenfaktor je 1 Kapital: r / ((1 - (1 + r)^-n) (1 + r))."""
    return r / ((1.0 - (1.0 + r) ** -n) * (1.0 + r))


def test_pwr_median_der_pruefung():
    # 21 Jahresrenditen, abwechselnd 1.1 und 0.4: Median = 1.1 (11 von 21 Werten), also >= 0.5 und keine Ablehnung;
    # die unteren zehn Werte (0.4) dürfen den Median nicht bestimmen. PWR = prod(r) / sum_i prod_{j >= i} r_j * 100
    r = np.array([1.1 if i % 2 == 0 else 0.4 for i in range(21)])
    assert np.median(r) == 1.1
    soll = np.prod(r) / sum(np.prod(r[i:]) for i in range(21)) * 100
    out = np.asarray(sl.withdrawal_perfect_rate(r), dtype=float)
    assert out.shape == (1,)
    assert out[0] == pytest.approx(soll, rel=1e-12)


@pytest.mark.parametrize("er", [0.005, -0.005, 0.009])
def test_vpw_rendite_nahe_null(er):
    # vpw mit exp_return 0.005 % (|r| < 1e-4, Reihenform des Kerns): Anteil im ersten Jahr = PMT(r, n) mit
    # n = max_age - age = 30, also W = 1e6 r / ((1 - (1 + r)^-30)(1 + r)) (rund 1e6/30); ohne Inflation nominal = real
    r = er / 100
    soll = 1e6 * _pmt_due(r, 30)
    assert soll == pytest.approx(1e6 / 30, rel=2e-3)
    res, _, _ = _mit(sl.withdrawal_simulation, np.ones((2, 1)),
                     rule=sl.withdrawal_rule(type="vpw", exp_return=er, age=70, max_age=100), start_value=1e6)
    assert float(np.ravel(res["planned"])[0]) == pytest.approx(soll, rel=1e-10)


def test_abw_zielvermoegen_abgezinst():
    # abw, drei Planjahre, exp_return 5 %, fv 100000 (real): im ersten Jahr
    # W = (P - fv / 1.05^3) * PMT(0.05, 3) = (1e6 - 86383.76...) * 0.349720... = 319512.10...
    r, n, P, fv = 0.05, 3, 1e6, 1e5
    soll = (P - fv / (1.0 + r) ** n) * _pmt_due(r, n)
    assert soll == pytest.approx(319512.103, rel=1e-8)
    res, _, _ = _mit(sl.withdrawal_simulation, np.ones((3, 1)),
                     rule=sl.withdrawal_rule(type="abw", exp_return=5, fv=fv), start_value=P)
    assert float(np.ravel(res["planned"])[0]) == pytest.approx(soll, rel=1e-12)


def test_vorabpauschale_pfadende_vorauszahlung_nicht_gedeckt():
    # Ein Jahr, Rendite 2 (u: 1 -> 2), keine Entnahme, Basiszins 20 %, Teilfreistellung 0, Pauschbetrag 0,
    # Verkaufskosten 99 %. Vorabpauschale = n min(0.7 * 0.2 * u0, u - u0) = 1000 * 0.14 = 140 (Basis 1000 + 140);
    # Vorauszahlung 140 TAU = 36.925. Der Verkauf des ganzen Depots bringt netto nur 2000 * 0.01 = 20 (Verlust
    # 20 - 1140, keine Steuer): die Vorauszahlung ist nicht gedeckt, Steuern = 20, Endvermögen 0. Die geringere
    # endgültige Steuer (Verlust deckt die Vorabpauschale) wird dann nicht erstattet.
    res, _, _ = _mit(sl.withdrawal_simulation, np.array([[2.0]]), rule=sl.withdrawal_rule(type="constant", rate=0),
                     start_value=1000, tax=sl.tax_profile(sparer_pauschbetrag=0), partial_exemption=0, base_rate=20,
                     sale_cost=99)
    p = res["paths"].iloc[0]
    assert 140 * TAU > 20
    assert float(p["taxes"]) == pytest.approx(20.0, rel=1e-12)
    assert float(p["terminal_nominal"]) == 0.0 and float(p["terminal_real"]) == 0.0


def test_tarifweg_saldo_bei_wertlosem_depot():
    # Tarifweg mit Günstigerprüfung und zvE 0 (Kapitalerträge unter dem Grundfreibetrag: Steuer insgesamt 0),
    # Pauschbetrag 0, Teilfreistellung 0, Entnahme am Periodenende, Renditen 2 und 0, constant 10 % von 1000.
    # Jahr 1: Verkauf G1 = 100 / (1 - 0.5 TAU) (Gewinnanteil 1/2), Steuer 0.5 G1 TAU; Vorabpauschale
    # (1000 - G1/2) * 0.7 * 0.032. Jahr 2: Erstattung 0.5 G1 TAU (Saldo der Veranlagung) fällig, Steuer auf die
    # Vorabpauschale; das Depot ist nach der Rendite 0 wertlos, es wird nichts verkauft: Konsum = Erstattung minus
    # Vorabpauschalensteuer, Steuern insgesamt 0 (auch die Vorabpauschalensteuer wird erstattet).
    tp = sl.tax_profile(sparer_pauschbetrag=0, guenstigerpruefung=True, income=sl.income_tariff(0))
    res, _, _ = _mit(sl.withdrawal_simulation, np.array([[2.0], [0.0]]),
                     rule=sl.withdrawal_rule(type="constant", rate=10), start_value=1000, tax=tp, partial_exemption=0,
                     timing="end")
    g1 = 100 / (1 - 0.5 * TAU)
    vp = (1000 - g1 / 2) * 0.7 * 0.032
    sp = np.ravel(res["spending"])
    assert sp[0] == pytest.approx(100.0, rel=1e-12)
    assert sp[1] == pytest.approx(0.5 * g1 * TAU - vp * TAU, rel=1e-10)
    p = res["paths"].iloc[0]
    assert math.isfinite(float(p["taxes"])) and float(p["taxes"]) == pytest.approx(0.0, abs=1e-9)
    assert float(p["terminal_nominal"]) == 0.0

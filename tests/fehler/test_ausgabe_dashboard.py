"""Dashboard und Druckausgaben in Python (Gegenstück zu tests/methodik/test-ausgabe-dashboard.R; Sollwerte und
Herleitungen dort): Fenster der rollierenden Renditen, Linien je Vorzeichen, Endwert fehlend bzw. unendlich, Ausschnitt
der Zielplanung, Hebeltabellen, Schwelle der Gewichtssumme, Druck von Strategie, Steuerteil, Detailanalyse und Tarif.
Dazu nur Python: Linien mit Lücken über mehr als 1600 Punkte, fma aus dem Kern (Python vor 3.13), Zahltexte unter
deutscher Spracheinstellung, Gebührensumme je Thread, Zeilentrenner der Tarifdatei. Python und Julia: Überlauf der
Achsenteilung (Fehler des Kerns)."""
import concurrent.futures as cf
import contextlib
import io
import locale
import math
import os
import random
import tempfile
import warnings
from fractions import Fraction

import numpy as np
import pandas as pd
import pytest

import simlev as sl
from simlev import _ext, _dsh_dashboard as DB, _iau_svg as SVG, _pla_planning as PL, _ueb_sensitivity as SE
from simlev._r.rformat import r_sprintf


def _still(f, *a, **k):
    with contextlib.redirect_stderr(io.StringIO()), warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return f(*a, **k)


def _rv55(x, par, nout):
    out = np.empty(nout)
    _ext.research_vec(55, np.ascontiguousarray(np.asarray(x, dtype=np.float64)),
                      np.asarray(par, dtype=np.float64), out)
    return out


def _tage(n, start="2020-01-01"):
    return pd.DataFrame({"date": pd.date_range(start, periods=n, freq="D")})


def test_rollierend_fenster_in_jahren():
    n = 1200
    t = np.arange(n, dtype=np.float64)
    v = 100 * 1.1 ** (t / 365.25)
    r = v[1:] / v[:-1] - 1
    for w, D in ((1, 365), (0.5, 183), (2, 730)):
        o = _rv55(np.concatenate([r, t]), [5, n, w], n + 5)
        assert list(o[:3]) == [D, D + 1, n - D]
        assert np.allclose(o[5:5 + n - D], 10, rtol=1e-10, atol=0)
    assert list(_rv55(np.concatenate([r, t]), [5, n, 0.3], n + 5)[3:5]) == [110, 0]
    assert _rv55(np.concatenate([r[:99], t[:100]]), [5, 100, 1], 105)[2] == 0
    # Hülle: Standard ein Jahr, Titel
    d = _tage(n)
    d["A"] = v
    res = _still(sl.simulation, d, sl.create_strategy(A=sl.asset_config(share=1.0)))
    rr = DB._rolling_returns(res)
    assert rr["window"] == 365 and rr["idx"][0] == 365 and len(rr["values"]) == n - 365
    assert rr["title"] == "Rollierende 1-Jahres-Renditen (annualisiert)"
    assert DB._rolling_returns(res, 0.5)["title"] == "Rollierende 6-Monats-Renditen (annualisiert)"
    assert DB._rolling_returns(res, 0.3)["title"] == "Rollierende 110-Tage-Renditen (annualisiert)"


def test_linien_je_vorzeichen():
    lx, pos, neg = DB._sign_lines([0, 1, 2], [2, -2, 1])
    assert np.allclose(lx, [0, 0.5, 1, 5 / 3, 2], rtol=0, atol=1e-15)
    assert np.array_equal(np.isnan(pos), [False, False, True, False, False])
    assert np.array_equal(np.isnan(neg), [True, False, False, False, True])
    assert list(pos[[0, 1, 3, 4]]) == [2, 0, 0, 1] and list(neg[1:4]) == [0, -2, 0]


def test_endwert_fehlend_unendlich():
    assert DB._format_amount([math.nan, math.inf, -math.inf], signif3=True) == ["NA", "Inf Mio.", "-Inf Mio."]
    rng = np.random.default_rng(3)
    d = _tage(400)
    d["A"] = 100 * np.cumprod(1 + rng.normal(0, 0.01, 400))
    res = _still(sl.simulation, d, sl.create_strategy(A=sl.asset_config(share=1.0)))
    for z in (math.nan, math.inf):
        w = np.asarray(res["worth"], dtype=float).copy()
        w[-1] = z
        r2 = res.copy() if hasattr(res, "copy") else res
        r2["worth"] = w
        assert len(str(r2.plot().svg)) > 100
    with pytest.raises(Exception, match="rolling_window"):
        res.plot(rolling_window=0)


def test_linien_mit_luecken_ueber_1600_punkte():
    # Gesetz: eine Lücke unterbricht die Linie auch nach dem Ausdünnen (genau ein NaN-Punkt zwischen den Abschnitten);
    # ohne Lücke wie bisher
    n = 4000
    xs = np.arange(n, dtype=float)
    ys = np.sin(xs / 50)
    ys[2000:2010] = np.nan
    ox, oy = SVG._decimate(xs, ys)
    assert int(np.isnan(oy).sum()) == 1
    k = int(np.flatnonzero(np.isnan(oy))[0])
    assert ox[k - 1] < 2000 and ox[k + 1] >= 2010 and ox[k] == 2009
    ys2 = np.sin(xs / 50)
    a, b = SVG._decimate(xs, ys2)
    assert not np.isnan(b).any() and len(a) <= 1600


def test_zielplanung_ausschnitt():
    g = np.array([1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 1e5, 1e6])
    assert list(g[PL._goal_keep(g, 1000.0, 10000.0)]) == [50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    assert list(g[PL._goal_keep(g, 0.0, 100.0)]) == [5, 10, 20, 50, 100, 200]


def test_hebeltabelle():
    assert SE._sens_best_line([0.1, 0.3, 0.2], "cagr") == (2, 0)
    assert SE._sens_best_line([0.1, 0.05, 0.2], "max_drawdown") == (2, 1)
    assert SE._sens_best_line([0.1, 0.05, 0.2], "skewness") == (0, 0)
    rng = np.random.default_rng(5)
    d = _tage(500, "2018-01-01")
    d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, 500))
    s = _still(sl.sensitivity_leverage, d, index="A", leverages=[1, 2], cores=1,
               metrics=lambda r: {"cagr": r["cagr"], "eigen": 1 / 3})
    p = str(s)
    assert "eigen" in p and "0.3333" in p
    with pytest.raises(Exception, match="keine Spalte des Ergebnisses; möglich: cagr, eigen"):
        s.plot(metric="zz")


def test_gewichtssumme_und_druck_strategie():
    st1 = sl.create_strategy(A=sl.asset_config(share=0.500002), B=sl.asset_config(share=0.5))
    st2 = sl.create_strategy(A=sl.asset_config(share=0.5000005), B=sl.asset_config(share=0.5))
    assert "Anteile summieren sich auf 1.000002" in st1.summary_text()
    assert "Hinweis" not in st2.summary_text()
    d = _tage(60)
    d["A"] = 100.0 + np.arange(60)
    d["B"] = 100.0
    with pytest.raises(Exception, match="1.000002"):
        _still(sl.simulation, d, st1)
    _still(sl.simulation, d, st2)
    assert "Anteil: 12.5%" in str(sl.create_strategy(A=sl.asset_config(share=0.125), B=sl.asset_config(share=0.875)))
    assert "Teilfrei" not in str(sl.asset_config("etf", tax_regime="capital_gains"))
    assert "Teilfrei" in str(sl.asset_config("etc", tax_regime="investment_fund"))


def test_steuerteil_mit_tax_profile():
    d = _tage(400)
    d["A"] = 100.0
    st = sl.create_strategy(A=sl.asset_config(share=1.0))
    r1 = _still(sl.simulation, d, st, tax=sl.tax_profile(base_rate=0))
    r0 = _still(sl.simulation, d, st)
    assert "Gezahlte Steuern: 0.00 EUR" in str(r1)
    assert "Steuern" not in str(r0)
    s1 = sl.summary(r1)
    assert "Gezahlte Steuern 0.00 EUR" in s1.format() and s1["tax_profile"] is True


def test_detailanalyse_zeitraeume():
    rng = np.random.default_rng(2)
    d = _tage(400)
    d["A"] = 100 * np.cumprod(1 + rng.normal(0, 0.01, 400))
    p = str(_still(sl.result_analysis, {"x": d, "y": d.iloc[100:]}))
    assert "x: 2020-01-01 bis 2021-02-03" in p and "y: 2020-04-10 bis 2021-02-03" in p
    dd = _tage(5, "2024-01-01")
    dd["A"] = [100.0, 101, 99, 98, 102]
    r = _still(sl.simulation, dd, sl.create_strategy(A=sl.asset_config(share=1.0)))
    assert r["statistics"]["longest_drawdown"] == 2
    m = _still(sl.result_analysis, r)["metrics"]
    assert float(m.loc["longest_drawdown_days"].iloc[0]) == 3


def _tarif(zeilen, sep="\n"):
    f = tempfile.NamedTemporaryFile("w", suffix=".csv", delete=False, encoding="utf-8", newline="")
    f.write(sep.join(zeilen) + sep)
    f.close()
    return f.name


_ZONEN = ["art,ab,bezug,teiler,a,b,c", "zone,0,0,1,0,0,0", "zone,7665,7664,10000,883.745,1500,0",
          "zone,12740,12739,10000,228.74,2397,989.0625", "zone,52152,0,1,0,0.42,-7914", "soli,972,,,5.5,20,"]


def test_tarif_koeffizienten_und_geltung():
    p = _tarif(["# Geltung: X"] + _ZONEN)
    try:
        tt = sl.tax_tariff(p)
        txt = str(tt)
    finally:
        os.remove(p)
    assert tt["geltung"] is None
    assert "(883,745 · y + 1 500) · y" in txt and "(228,74 · z + 2 397) · z + 989,0625" in txt


def test_tarif_zeilentrenner():
    # Gesetz: Zeilen enden nur an LF, CRLF oder CR (wie R und Julia); ein Seitenvorschub in einer Kommentarzeile
    # trennt nicht (bis 1.6.6 entstand eine Datenzeile "mit Seitenvorschub")
    p1 = _tarif(["# Kommentar\x0cmit Seitenvorschub"] + _ZONEN)
    p2 = _tarif(["# Kommentar mit Seitenvorschub"] + _ZONEN, sep="\r\n")
    try:
        a, b = sl.tax_tariff(p1), sl.tax_tariff(p2)
    finally:
        os.remove(p1)
        os.remove(p2)
    assert a["zones"].equals(b["zones"])


def test_fma_aus_dem_kern():
    # Sollwert: fma(a, b, c) = a * b + c einmal gerundet (ISO C 7.12.13.1); Referenz exakt über Brüche
    rnd = random.Random(7)
    for _ in range(3000):
        a, b = rnd.uniform(-1e3, 1e3), rnd.uniform(-1e3, 1e3)
        c = -a * b * (1 + rnd.uniform(-1e-9, 1e-9))
        assert SVG._fma(a, b, c) == float(Fraction(a) * Fraction(b) + Fraction(c))
    assert math.isnan(SVG._fma(math.inf, 0.0, 1.0)) and math.isnan(SVG._fma(math.inf, 1.0, -math.inf))
    assert SVG._fma(1e308, 10.0, 0.0) == math.inf and SVG._fma(-1e308, 10.0, 0.0) == -math.inf


def test_zahltexte_unter_deutscher_spracheinstellung():
    pfad = os.environ.get("SIMLEV_LOCPATH")
    if not pfad:
        pytest.skip("SIMLEV_LOCPATH nicht gesetzt")
    alt_lp, alt = os.environ.get("LOCPATH"), locale.setlocale(locale.LC_NUMERIC)
    os.environ["LOCPATH"] = pfad
    try:
        try:
            locale.setlocale(locale.LC_NUMERIC, "de_DE.UTF-8")
        except locale.Error:
            pytest.skip("de_DE.UTF-8 nicht vorhanden")
        assert r_sprintf("%.2f", 7.5) == "7.50" and r_sprintf("%g", 0.25) == "0.25"
    finally:
        locale.setlocale(locale.LC_NUMERIC, alt)
        if alt_lp is None:
            os.environ.pop("LOCPATH", None)
        else:
            os.environ["LOCPATH"] = alt_lp


def test_gebuehren_je_thread():
    # Gesetz: derselbe Lauf liefert in Threads dieselben gezahlten Gebühren wie allein
    rng = np.random.default_rng(9)
    d = _tage(300)
    d["A"] = 100 * np.cumprod(1 + rng.normal(0, 0.01, 300))
    d["B"] = 100 * np.cumprod(1 + rng.normal(0, 0.01, 300))

    def lauf(k):
        st = sl.create_strategy(A=sl.asset_config(share=0.5), B=sl.asset_config(share=0.5))
        r = _still(sl.simulation, d, st, costs=sl.sim_costs(order_fee=1 + k), rebalance=sl.rebalance_plan(span=1),
                   start_value=10000 + 1000 * k)
        return float(r["fees_paid"])
    allein = [lauf(k) for k in range(8)]
    with cf.ThreadPoolExecutor(4) as ex:
        par = list(ex.map(lauf, list(range(8)) * 3))
    assert par == allein * 3


def test_achsenteilung_ueberlauf():
    # Achsenteilung r_pretty (Kern): gültige Teilung unverändert; ist die Spannweite nicht darstellbar, bricht der Kern
    # mit dem Text m.r_pretty ab (ValueError, derselbe Text wie in Julia)
    from simlev._ipr_pruefen import chk_msg
    assert SVG.r_pretty(0.0, 1.0).tolist() == [0.0, 0.2, 0.4, 0.6000000000000001, 0.8, 1.0]
    for lo, hi in ((-1e308, 1e308), (-1.7976931348623157e308, 1.7976931348623157e308)):
        with pytest.raises(ValueError) as e:
            SVG.r_pretty(lo, hi)
        assert str(e.value) == chk_msg("m.r_pretty", "r_pretty")

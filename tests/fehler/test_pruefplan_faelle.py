"""Fälle für Einheiten, die am Stand ohne eigenen Test blieben (Prüfplan, Klasse ungeprüft); je Fall ein Sollwert, der
unabhängig von SimLev belegt ist (geschlossene Form, Kalenderrechnung oder Gegenrechnung), wie
tests/fehler/test-pruefplan-faelle.R und pruefplan_faelle.jl."""
import numpy as np

from simlev import _pz_gzu


def test_betafunktion_kleiner_formparameter():
    # I_x(a, 1) = x^a und I_x(1, b) = 1 - (1 - x)^b; Kern: Reihe für kleinen Parameter, nur über den Prüfzugang
    # erreichbar. Sollwerte mit decimal auf 60 Stellen am exakten Gleitkommawert der Eingabe.
    oben = [(0.1, 1e-4, 0.00023023200184341366), (0.3, 1e-8, 1.2039727970781835e-08),
            (0.5, 5e-4, 0.0003465135405906454), (0.25, 1e-3, 0.001385333898971076)]
    for x, a, s in oben:
        v = float(np.asarray(_pz_gzu.pbeta(x, a, 1.0, lower_tail=False)).ravel()[0])
        assert abs(v / s - 1) < 1e-12, (x, a, v)
    unten = [(0.5, 1e-4, 6.931231584642809e-05), (0.7, 1e-8, 1.2039727970781833e-08), (0.9, 5e-4, 0.0011506300634948506)]
    for x, b, s in unten:
        v = float(np.asarray(_pz_gzu.pbeta(x, 1.0, b)).ravel()[0])
        assert abs(v / s - 1) < 1e-12, (x, b, v)


def _daten(n, start, f):
    import datetime as _dt
    import pandas as pd
    t = np.arange(1, n + 1)
    d0 = _dt.date.fromisoformat(start)
    return pd.DataFrame({"date": pd.to_datetime([d0 + _dt.timedelta(days=int(i)) for i in range(n)]), "A": f(t)})


def test_parameterbereich_ganzzahlig_raster():
    # Raster von param_range(10, 40, n = 4): 10 + 10 k (arithmetische Folge); über die Parametersuche
    import contextlib, io, warnings
    import simlev as sl
    d = _daten(300, "2010-01-01", lambda t: 100 * np.cumprod(1 + 3e-4 + 0.01 * np.sin(1.3 * t)))
    st = sl.create_strategy(A=sl.asset_config("etf", "signal", signal_buy="buy", signal_sell="sell"))
    with warnings.catch_warnings(), contextlib.redirect_stderr(io.StringIO()):
        warnings.simplefilter("ignore")
        ps = sl.param_search(d, lambda p: {"strategy": st, "signal": lambda df: sl.signal_sma(df["A"], p["n"])},
                             sl.param_space(n=sl.param_range(10, 40, n=4)), cores=1)
    assert [float(v) for v in ps["results"]["n"]] == [10.0, 20.0, 30.0, 40.0]


def test_regime_bootstrap_kalendertage_wie_zeilen():
    # vol_unit = "days" (_boot_days): ohne Lücken ist ein Fenster von 20 Kalendertagen eines von 20 Zeilen
    import contextlib, io
    import simlev as sl
    d = _daten(400, "2019-01-01", lambda t: 100 * np.cumprod(1 + 2e-4 + 0.01 * np.sin(0.7 * t) * (1 + (t > 200))))
    cfg = sl.bootstrap_config({"a": "A"}, input="prices")

    def lauf(u):
        with contextlib.redirect_stderr(io.StringIO()):
            return sl.bootstrap(d, cfg, method="regime", n=3, path_length=100, params={"vol_window": 20, "vol_unit": u},
                                seed=3, cores=1, progress=False)
    a, b = lauf("days"), lauf("rows")
    assert all(np.asarray(x, dtype=float).tobytes() == np.asarray(y, dtype=float).tobytes()
               for x, y in zip(a["paths"], b["paths"]))


def test_bedingungen_mit_datum():
    # regime_subset mit R-Ausdrücken; Zeichenketten aus datetime.strftime (Gebietsschema C); Sollwert: Zeilenzahl aus der
    # Kalenderrechnung (2020: 366 Tage, der 29.02. ist Tag 60)
    import datetime as _dt
    import pandas as pd
    import simlev as sl
    n = 366
    dt = [_dt.date(2020, 1, 1) + _dt.timedelta(days=i) for i in range(n)]
    d = pd.DataFrame({"date": pd.to_datetime(dt), "x": np.arange(1, n + 1),
                      "s1": [x.strftime("%a %d %b %y") for x in dt], "s2": [x.strftime("%A %j %Y") for x in dt],
                      "s3": [x.strftime("%Y-%m-%d") + " 12:30:07.25" for x in dt]})
    assert len(sl.regime_subset(d, 'as.Date(s1, format = "%a %d %b %y") == date')) == n
    assert len(sl.regime_subset(d, 'as.Date(s2, format = "%A %j %Y") == date')) == n
    assert len(sl.regime_subset(d, 'as.Date(s3, format = "%Y-%m-%d %H:%M:%OS") == date')) == n
    assert len(sl.regime_subset(d, 'date - as.Date("2020-01-01") >= 59')) == n - 59


def test_isna_strict_und_platzhalter_der_signaturen():
    # isna_strict: fehlend genau bei NaN (IEEE 754: x != x); Platzhalter der Standardwerte in Signaturen wie in R
    # (R: formals(simulation)$costs ist sim_costs(), formals(wrapper_config)$costs ist funds_costs())
    import inspect
    import simlev as sl
    assert list(sl.isna_strict(np.array([1.0, np.nan, -np.inf, 0.0]))) == [False, True, False, False]
    assert str(inspect.signature(sl.simulation).parameters["costs"]).endswith("= sim_costs()")
    assert str(inspect.signature(sl.wrapper_config).parameters["costs"]).endswith("= funds_costs()")


def test_druck_parameterbereich_verwahrkosten_konfiguration(capsys):
    # Sollwerte von Hand aus den Bausteinen (wie tests/fehler/test-pruefplan-faelle.R)
    import simlev as sl
    from simlev import _sim_blocks
    r = sl.param_range(10, 40, n=4)
    assert r.format() == "SimLev-Parameterbereich: Bereich [10, 40], Raster 4 Punkte"
    assert _sim_blocks._custody_text(30) == "30 EUR je Jahr (am 31.12., im ersten und im letzten Jahr anteilig)"
    a = sl.asset_config("etf", "bnh")
    capsys.readouterr()
    a.summary()
    s1 = capsys.readouterr().out
    print(a)
    s2 = capsys.readouterr().out
    assert s1 == s2 and s1.strip() != ""


def test_rlist_text_attribute_druck(capsys):
    # Sollwerte aus der Bauvorschrift von RList (python/simlev/_r/rlist.py): Text <Klasse: Schlüssel>, print gibt
    # den Text aus und das Objekt zurück, del über Attribut entfernt den Schlüssel, fehlender Schlüssel AttributeError
    import pytest
    from simlev._r.rlist import RList
    r = RList([("u", 1), ("v", 2)])
    assert r.format() == "<RList: u, v>"
    assert r.print() is r and capsys.readouterr().out == "<RList: u, v>\n"
    del r.u
    assert list(r.keys()) == ["v"]
    with pytest.raises(AttributeError):
        del r.w

    class _P:
        def __init__(self):
            self.t = []

        def text(self, s):
            self.t.append(s)
    p = _P()
    r._repr_pretty_(p, False)
    assert "".join(p.t) == "<RList: v>"

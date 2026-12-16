"""Szenarien mit eigenen Annahmen und Stresstests (Gegenstück zu ``r/R/sze_scenarios.R``).

- :func:`scenario_risk`     Portfolio-Kennzahlen auf (gewichteten) Szenarien
- :func:`scenario_crisis`     ein Portfolio durch historische Krisenfenster

Diese Datei enthält:
  SimLevScenarios()  Szenarien aus :func:`scenario_entropy_pooling` bzw. :func:`scenario_copula`.
  _matprod()  ``A %m% B`` (slc-Matrixprodukt).
  _scen_copula_line()
  _named_weights()
  _isnum_arr()
  _DEFAULT_CRISES
Hüllen im Modul simlev._ext: src/_ext_sze.cpp (slc_scen_crisis); Rechnung in slc_sze_scen.cpp, slc_sze_scen.h
  (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from . import _gla_lib_linalg
from . import (
    _gnu_dependence as _dep_gnu, _abh_dependence as _dep_abh, _kon_dependence as _dep_kon_dependence,
    _sze_dependence as _dep_sze, _gnu_data_prep as _dep_gnu_data_prep, _idx_backcast as _dep_backcast
)
from ._r import fmt as _fmt
from ._r.rlist import RList
from ._r.rnum import r_sum
from ._ind_util import _is_num_scalar
from ._gnu_util import _message
from ._ipr_pruefen import chk_msg, chk_stop

__all__ = ["scenario_risk", "scenario_crisis", "SimLevScenarios"]


class SimLevScenarios(RList):
    """Szenarien aus :func:`scenario_entropy_pooling` bzw. :func:`scenario_copula`."""

    r_class = ("SimLevScenarios",)

    def format(self):
        x = self
        fr = {"week": "Woche", "day": "Tag", "month": "Monat"}[x["frequency"]]
        lines = [_fmt.sprintf("SimLev-Szenarien (%s): %d Szenarien, effektiv %.0f, Renditen in %% je %s",
                              x["kind"], len(x["scenarios"]), float(x["effective_n"]), fr)]
        cop = x.get("copula")
        if cop is not None:
            lines.append(_scen_copula_line(x))
        s = x["summary"]
        y = pd.DataFrame({"Variable": s["var"].to_numpy(dtype=object),
                          "Mittel vorher": _dep_abh._sprintf_vec("%.3f", s["mean_prior"].to_numpy(dtype=np.float64)),
                          "Mittel nachher": _dep_abh._sprintf_vec("%.3f", s["mean_post"].to_numpy(dtype=np.float64)),
                          "Sd vorher": _dep_abh._sprintf_vec("%.3f", s["sd_prior"].to_numpy(dtype=np.float64)),
                          "Sd nachher": _dep_abh._sprintf_vec("%.3f", s["sd_post"].to_numpy(dtype=np.float64))})
        lines.append(_fmt.print_data_frame(y, row_names=False))
        lines.append("\nKorrelation nachher")
        C = x["correlation"]
        if isinstance(C, pd.DataFrame):
            lines.append(_fmt.print_matrix(pd.DataFrame(_fmt.r_round(C.to_numpy(dtype=np.float64), 3),
                                                        index=C.index, columns=C.columns)))
        else:
            lines.append(_fmt.print_matrix(_fmt.r_round(np.asarray(C, dtype=np.float64), 3)))
        return "\n".join(lines)


def _matprod(A, B):
    """``A %m% B`` (slc-Matrixprodukt)."""
    return np.asarray(_gla_lib_linalg.matmul(np.asarray(A, dtype=np.float64), np.asarray(B, dtype=np.float64)),
                      dtype=np.float64)


def _scen_copula_line(x):
    """Kopfzeile der Copula in ``print`` (seit 1.6.6 auch Paar- und Vine-Copula), wie R ``.scen_copula_line``."""
    cop = x["copula"]
    st = x.get("stress")
    extra = ""
    if st:
        extra = ", Stress: " + "; ".join(_fmt.sprintf("%s in [%g, %g]", k, float(np.asarray(b, float)[0]),
                                                     float(np.asarray(b, float)[1])) for k, b in st.items())
    if cop.get("vine") is not None:
        from . import _abh_vine as _vine
        v = cop["vine"]
        return _fmt.sprintf("Copula: %s, %d Reihen, %d Paare (%s), Kriterium %s%s", _vine._LAB[v["structure"]],
                            len(v["assets"]), len(v["pairs"]), _vine._vine_counts(list(v["pairs"]["family"])),
                            _dep_gnu._cop_crit_text(v["criterion"]), extra)
    if cop.get("pair") is not None:
        return _fmt.sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop["family"], _dep_gnu._cop_crit_text(cop["criterion"]), extra)
    return _fmt.sprintf("Copula: %s, Freiheitsgrade %.1f%s", cop["family"], float(cop["df"]), extra)


def _named_weights(weights):
    if isinstance(weights, pd.Series):
        return [str(i) for i in weights.index], weights.to_numpy()
    if isinstance(weights, Mapping):
        return [str(k) for k in weights.keys()], np.array(list(weights.values()), dtype=object)
    return None, np.atleast_1d(np.asarray(weights))


def _isnum_arr(a):
    a = np.asarray(a)
    if a.dtype.kind in "fiu":
        return True
    if a.dtype == object:
        return all(_is_num_scalar(v) for v in a)
    return False


def scenario_risk(x, weights, *, alpha=0.05):
    """Portfolio-Kennzahlen auf Szenarien (gewichtet mit ``x.prob``).

    Berechnet die Portfoliorendite r_j = Σ_i w_i X_ji je Szenario und daraus Kennzahlen, gewichtet mit den
    Szenario-Wahrscheinlichkeiten ``x["prob"]`` (z. B. nach ``scenario_entropy_pooling()``). Quantile sind die
    kleinste Szenariorendite, bei der die kumulierte Wahrscheinlichkeit den Wert erreicht (verglichen mit
    a (1 - 4ε) für das Niveau a, ε = Maschinengenauigkeit 2.2e-16). Der CVaR ist der
    erwartete Verlust in der Wahrscheinlichkeitsmasse ``alpha`` der schlechtesten Szenarien (Rockafellar & Uryasev
    2002): Szenarien unterhalb des VaR zählen voll, das Grenzszenario (das den VaR bestimmt) mit dem Teil seiner
    Wahrscheinlichkeit, der die Masse auf ``alpha`` auffüllt. Damit ist der CVaR kohärent und fällt monoton in
    ``alpha``. Dieser Weg passt zu ungleich gewichteten Szenarien. ``result_analysis()`` und die
    Kennzahl ``cvar`` von ``portfolio_optimize()`` rechnen den historischen CVaR dagegen wie PerformanceAnalytics:
    Mittel
    aller Verluste ab dem Quantil nach Typ 7. Bei gleich gewichteten Szenarien und ganzzahligem α n ohne gleiche
    Werte stimmen beide überein, sonst unterscheiden sie sich meist erst in der vierten Stelle.

    Args:
        x: Objekt der Klasse ``SimLevScenarios`` aus ``scenario_entropy_pooling()`` oder ``scenario_copula()``.
        weights: Benannter Gewichtsvektor (Anteile, Namen = Anlagespalten der Szenarien); wird nicht normiert.
        alpha: Tail-Wahrscheinlichkeit als Anteil für VaR und CVaR (Standard 0.05).

    Returns:
        Benannter numerischer Vektor: ``mean``, ``volatility`` (gewichtete Standardabweichung ohne
        Freiheitsgradkorrektur), ``var``, ``cvar`` (Verluste positiv), ``q05``,
        ``q50``, ``q95`` (Quantile der Portfoliorendite mit Vorzeichen) in der Einheit der Szenarien (bei
        Kursdaten Prozent je Periode) sowie ``prob_loss`` (Wahrscheinlichkeit einer negativen Rendite als Anteil 0
        bis 1).

    Literatur:
        Rockafellar, R. T. & Uryasev, S. (2002), Conditional value-at-risk for general loss distributions, Journal
        of Banking & Finance 26(7), 1443-1471.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_mean("aktien", -0.2)])
        print(simlev.scenario_risk(ep, {"aktien": 0.6, "anleihen": 0.4}))
    """
    if not isinstance(x, SimLevScenarios):
        chk_stop("c.m_scenario_risk")
    av = np.atleast_1d(np.asarray(alpha, dtype=object))
    if not (av.size == 1 and _is_num_scalar(av[0]) and math.isfinite(float(av[0])) and 0 < float(av[0]) < 1
            and not _dep_gnu.chk_is_factor(alpha)):                # seit 1.6.4 ohne Wert
        chk_stop("c.m_scenario_risk_2")
    alpha = float(av[0])
    names, vals = _named_weights(weights)
    if (not _isnum_arr(vals) or names is None or not names or any(nm_ == "" for nm_ in names)
            or _dep_gnu.chk_is_factor(weights)):                   # seit 1.6.4 auch leer wie R
        chk_stop("c.m_scenario_risk_3")
    if not np.isfinite(np.asarray(vals, dtype=np.float64)).all():
        _dep_gnu.chk_stop("e3.werte", "scenario_risk", "weights")   # seit 1.6.4
    if len(set(names)) < len(names):
        _dep_gnu.chk_stop("e2.doppelt", "scenario_risk", "weights")
    unk = [nm_ for nm_ in names if nm_ not in x["scenarios"].columns]
    if unk:
        raise ValueError(chk_msg("m.scenario_risk", ", ".join("'%s'" % u for u in dict.fromkeys(unk))))
    w = np.asarray(vals, dtype=np.float64)
    X = x["scenarios"][names].to_numpy(dtype=np.float64)
    q = np.asarray(x["prob"], dtype=np.float64)
    r = _matprod(X, w.reshape(-1, 1)).ravel()
    # seit 1.7.0 im Kern (sze_scenario_risk; Quantile mit Toleranz, CVaR nach Rockafellar & Uryasev)
    o = np.empty(8)
    x_rq = np.ascontiguousarray(np.asarray(np.concatenate([r, q]), dtype=np.float64).ravel())
    _ext.sze_scenario_risk(x_rq, float(r.size), float(alpha), o)
    return pd.Series(dict(zip(["mean", "volatility", "var", "cvar", "q05", "q50", "q95", "prob_loss"], [float(v) for v in o])))


_DEFAULT_CRISES = pd.DataFrame({
    "crisis": ["Ölkrise 1973/74", "Schwarzer Montag 1987", "Dotcom 2000-02", "Finanzkrise 2007-09",
               "Eurokrise 2011", "Covid 2020", "Inflation/Zinsen 2022"],
    "start": np.array(["1973-01-11", "1987-08-25", "2000-03-24", "2007-10-09", "2011-04-29", "2020-02-19", "2022-01-03"],
                      dtype="datetime64[D]"),
    "end": np.array(["1974-10-03", "1987-12-04", "2002-10-09", "2009-03-09", "2011-10-03", "2020-03-23", "2022-10-12"],
                    dtype="datetime64[D]")})


def scenario_crisis(data, weights, crises=None, *, rebalance=False):
    """Portfolio durch historische Krisen führen.

    Rechnet ein heutiges Portfolio durch historische Krisenfenster (Standard: große Aktienkrisen von 1973 bis
    2022, Hoch bis Tief des US-Aktienmarkts) und meldet Rendite, maximalen Drawdown und die Erholungsdauer nach
    dem Fensterende, je Anlage und für das Portfolio. Das Fenster beginnt an der ersten Datenzeile ab ``start``
    und endet an der letzten Zeile bis ``end``; fehlende Kurse werden mit dem letzten Wert fortgeschrieben. Krisen
    außerhalb des Datenzeitraums (oder mit höchstens einer Datenzeile im Fenster oder mit fehlendem Startkurs
    einer Anlage) werden übersprungen; liegt keine im
    Zeitraum, bricht die Funktion ab.

    Args:
        data: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus, keine Renditen, positiv),
            typischerweise täglich. Die Zeilen werden nach ``date`` sortiert (mit Hinweis, falls nötig); fehlende
            oder doppelte Daten sind ein Fehler.
        weights: Benannter Gewichtsvektor (Namen = Kursspalten), wird auf Summe 1 normiert (Summe muss positiv
            sein; unbekannte Namen sind ein Fehler).
        crises: DataFrame mit ``crisis`` (Name), ``start``, ``end`` (Date). ``None`` (Standard) = eingebaute Liste
            (siehe oben).
        rebalance: Logisch: ``False`` (Standard, Kaufen und Halten ab Fensterbeginn) oder ``True`` (an jeder
            Datenzeile auf die Gewichte zurück).

    Returns:
        DataFrame je Krise im Datenzeitraum: ``crisis``, ``start``, ``end`` (tatsächlich verwendete Datenzeilen),
        ``portfolio`` (Portfoliorendite im Fenster in Prozent), ``max_drawdown`` (maximaler Drawdown des
        Portfolios im Fenster in Prozent, höchstens 0), ``days_to_recover`` (Kalendertage ab Fensterende, bis der
        Kaufen-und-Halten-Wert des Portfolios (auch bei ``rebalance = True``) wieder den Wert bei Fensterbeginn
        erreicht; 0 = am Fensterende nicht darunter; ``NA`` = nicht erholt bzw. Daten enden) und je Anlage deren
        Rendite im Fenster in Prozent.
        Seit 1.6.5: ``days_to_recover`` auch, wenn das Fenster an der letzten Datenzeile endet (0, wenn der Wert dort
        nicht unter dem Start liegt); mit ``rebalance = True`` zusätzlich die Spalte ``days_to_recover_rebalanced``
        (Erholung des täglich umgeschichteten Portfolios, nach dem Fenster mit denselben Umschichtungen fortgeschrieben).
        Eine Anlage, die wie eine Ergebnisspalte heißt, ist ein Fehler; liegt eine Krise nur teilweise in den
        Daten (Beginn bzw. Ende mehr als 7 Tage daneben), kommt ein Hinweis; Anlagen mit Gewicht 0 brauchen keinen
        Startkurs.

    Details:
        Eingebaute Krisen (``crises = None``): Ölkrise 1973/74 (1973-01-11 bis 1974-10-03), Schwarzer Montag 1987
        (1987-08-25 bis 1987-12-04), Dotcom 2000-02 (2000-03-24 bis 2002-10-09), Finanzkrise 2007-09 (2007-10-09
        bis 2009-03-09), Eurokrise 2011 (2011-04-29 bis 2011-10-03), Covid 2020 (2020-02-19 bis 2020-03-23),
        Inflation/Zinsen 2022 (2022-01-03 bis 2022-10-12).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1460
        d = pd.DataFrame({"date": pd.date_range("2018-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.012, n))
        d["anleihen"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.003, n))
        kr = pd.DataFrame({"crisis": ["Test"], "start": pd.to_datetime(["2019-05-01"]), "end": pd.to_datetime(["2019-09-30"])})
        print(simlev.scenario_crisis(d, {"aktien": 0.6, "anleihen": 0.4}, crises=kr))
    """
    if crises is None:
        crises = _DEFAULT_CRISES
    if not isinstance(data, pd.DataFrame) or "date" not in data.columns:
        chk_stop("c.m_scenario_crisis")
    if not isinstance(crises, pd.DataFrame) or not all(c in crises.columns for c in ("crisis", "start", "end")):
        chk_stop("c.m_scenario_crisis_2")
    fn = "scenario_crisis"
    names, vals = _named_weights(weights)
    if (not _isnum_arr(vals) or names is None or not names or any(nm_ == "" for nm_ in names) or _dep_gnu.chk_is_factor(weights)
            or not np.isfinite(np.asarray(vals, dtype=np.float64)).all()):
        chk_stop("c.m_scenario_crisis_3")
    if len(set(names)) < len(names):
        _dep_gnu.chk_stop("e2.doppelt", fn, "weights")             # seit 1.6.4
    unk = [nm_ for nm_ in names if nm_ not in [c for c in data.columns if c != "date"]]
    if unk:
        raise ValueError(chk_msg("m.scenario_crisis", ", ".join("'%s'" % u for u in dict.fromkeys(unk))))
    _dep_gnu.chk_col_nofactor(data, "date", fn)                    # seit 1.6.4
    for k in names:
        _dep_kon_dependence._e4_numcol(data, k, fn)
    for k in ("start", "end"):
        if _dep_gnu.chk_is_factor(crises[k]):
            _dep_gnu.chk_stop("spalte_faktor", fn, k)
    rebalance = _dep_gnu.chk_bool1(rebalance, fn, "rebalance")
    wv = np.asarray(vals, dtype=np.float64)
    if r_sum(wv) <= 0:
        _dep_gnu.chk_stop("ut3.krise_summe", fn)                   # seit 1.6.4 ohne Wert und Zusatz
    # seit 1.6.5: Anlage mit dem Namen einer Ergebnisspalte ist ein Fehler
    res_cols = ["crisis", "start", "end", "portfolio", "max_drawdown", "days_to_recover"] + \
        (["days_to_recover_rebalanced"] if rebalance else [])
    kol = [k for k in dict.fromkeys(names) if k in res_cols]
    if kol:
        _dep_gnu.chk_stop("c.krise_name", fn, ", ".join("'%s'" % k for k in kol))
    data = _dep_sze._dep_sort_dates(data)
    d = _dep_gnu._dates_arr(data["date"].to_numpy())
    dd = _dep_gnu._days(d)
    cs = _dep_gnu._days(_dep_gnu_data_prep._to_date(crises["start"], "scenario_crisis: crises$start"))
    ce = _dep_gnu._days(_dep_gnu_data_prep._to_date(crises["end"], "scenario_crisis: crises$end"))
    P = np.column_stack([_dep_backcast._fill_na(_dep_gnu._dep_check_prices(_dep_abh._num(data[a]), a, d), "locf", keep_leading=True)
                         for a in names])
    # seit 1.7.0 im Kern (core/slc_sze_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
    nc = len(crises)
    ok = np.zeros(nc, dtype=np.uint8)
    se = np.zeros(2 * nc, dtype=np.int32)
    res = np.empty((4 + len(names)) * nc)
    nd = dd.size
    _ext.slc_scen_crisis(np.ascontiguousarray(P.ravel(order="F")), nd, len(names), np.ascontiguousarray(dd),
                         np.ascontiguousarray(wv), np.ascontiguousarray(cs, dtype=np.float64),
                         np.ascontiguousarray(ce, dtype=np.float64), bool(rebalance), ok, se, res)
    se = se.reshape((nc, 2), order="F")
    res = res.reshape((nc, 4 + len(names)), order="F")
    rows = []
    for i in range(nc):
        if not ok[i]:
            continue
        s, e = int(se[i, 0]) - 1, int(se[i, 1]) - 1
        if dd[s] - cs[i] > 7 or ce[i] - dd[e] > 7:             # seit 1.6.5: angeschnittene Krise
            _message(chk_msg("c.krise_teil", fn, str(crises["crisis"].iloc[i]), str(np.datetime64(int(dd[s]), "D")),
                             str(np.datetime64(int(dd[e]), "D")), str(np.datetime64(int(cs[i]), "D")),
                             str(np.datetime64(int(ce[i]), "D"))))
        row = {"crisis": crises["crisis"].iloc[i], "start": d[s], "end": d[e], "portfolio": float(res[i, 0]),
               "max_drawdown": float(res[i, 1]), "days_to_recover": float(res[i, 2])}
        if rebalance:                                          # seit 1.6.5: Erholung umgeschichtet
            row["days_to_recover_rebalanced"] = float(res[i, 3])
        for j, a in enumerate(names):
            row[a] = float(res[i, 4 + j])
        rows.append(row)
    if not rows:
        _dep_gnu.chk_stop("c.krise_keine", fn)                     # seit 1.6.5 mit Funktionsnamen
    out = pd.DataFrame(rows, columns=res_cols + list(dict.fromkeys(names)))
    out["start"] = out["start"].to_numpy(dtype="datetime64[D]")
    out["end"] = out["end"].to_numpy(dtype="datetime64[D]")
    return out


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["scenario_risk", "scenario_crisis", "SimLevScenarios"])

"""Parameterstudien um ``simulation()`` (R: ``sensitivity.R``).

- :func:`sensitivity_grid`         beliebige ``simulation()``-Argumente im Raster
- :func:`sensitivity_rebalancing`  Rebalancing-Frequenz, Versatz und Bänder
- :func:`planning_lumpsum_vs_dca`           Einmalanlage gegen gestreckten Einstieg
- :func:`series_leverage`         Hebelreihe aus einem Index (MSCI-Formel)
- :func:`sensitivity_leverage`     Kennzahlen über den Hebel, optimaler Hebel
"""
from __future__ import annotations

import importlib
import math
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._sim_base import _memo_seed_dates, _study_scope  # Prüf-Cache je Studie (seit 1.5.1)
from ._r import fmt as _fmt
from ._r.parallel import par_lapply as _par_lapply
from ._util import _laeufe_ausgeben, _lauf_sammeln
from .param_search import (_expand_grid, _isna, _match_arg, _py, _seq_by,
                           _cond_msg)
from .svg import (_res_fig, _res_finish, _res_line, _res_panel, _res_points, _res_range, _res_rect, _res_text,
                  _res_tx, _res_vline)
from ._util import _ext, _which_max
from . import _ext as _cext  # seit 1.6.7 (research_vec)
from .overfitting import _of_rv  # seit 1.6.7 (research_vec op 61)
from .data_prep import _e5_choice  # seit 1.6.4
from ._util import _fmt_vec
from ._r.rformat import r_format1  # seit 1.6.7 (cash_rate)
from .backcast import _fill_locf
from ._r.rlist import _PrintFormat
from ._pruefen import (chk_bool1, chk_cols, chk_cores, chk_col_nofactor, chk_col_type, chk_df, chk_int1, chk_max, chk_msg, chk_name1, chk_num1,  # 1.6.4
                       chk_range_text, chk_scalar, chk_stop)
from ._pruefen import SL_MAX_JAHRE, SL_MAX_MONATE, chk_fmt, chk_kennzahlen  # seit 1.6.4

__all__ = ["sensitivity_grid", "sensitivity_rebalancing", "planning_lumpsum_vs_dca", "series_leverage",
           "sensitivity_leverage", "SimLevSensitivity", "SimLevLumpSum"]

_NA = _fmt.NA_REAL
_NAN = _NA          # alle Verwendungen hier sind R's NA


def _numna(e):
    """Zahl oder NA (``None``/``pd.NA`` → NA); ein NaN behält sein Bitmuster (NA bleibt NA, NaN bleibt NaN)."""
    return _NA if (e is None or e is pd.NA or e is pd.NaT) else float(e)
_EPOCH = np.datetime64("1970-01-01", "D")


def _simulation():
    """``simulation(data, strategy, **args)`` mit aufgelösten sim_args (R: ``.sim_call``; seit 1.6.5 über den
    Studienkern ``_sim_prepared.py``)."""
    from ._sim_blocks import _sim_call
    return lambda data, strategy, **args: _sim_call(data, strategy, args)


def _args_set(args, over, who):
    from ._sim_blocks import _sim_args_set
    return _sim_args_set(args, over, who)


def _sens_check_sim(data, strategy):
    """``data`` und ``strategy`` für ``simulation()`` früh mit dessen Meldungen prüfen (R: ``.sens_check_sim``)."""
    from ._sim_base import _Frame
    if not isinstance(data, (pd.DataFrame, _Frame)):
        chk_stop("a.m_sim_check_inputs", chk_msg("tabelle.formen"))
    _e2_check_strategy(strategy)


def _e2_check_strategy(strategy):
    """``strategy`` wie ``simulation()``: nicht leer, alle Assets benannt; gleiche Meldungen (R: ``.e2_check_strategy``)."""
    try:
        n = 0 if strategy is None else len(strategy)
    except TypeError:
        n = 1
    if n == 0:
        chk_stop("a.m_sim_check_inputs_2")
    if not isinstance(strategy, Mapping) or any(k is None or str(k) == "" for k in strategy.keys()):
        chk_stop("a.m_sim_check_inputs_3")


def _e2_sim_args(sim_args, fn):
    """``sim_args`` wie R ``is.list``: ``None``, ``dict`` oder Liste/Tupel (R: unbenannte Liste; Einträge ohne Namen
    meldet ``_sim_args_set``); sonst Meldung ``liste``."""
    if sim_args is None or isinstance(sim_args, Mapping):
        return sim_args
    if isinstance(sim_args, (list, tuple)):
        return {"": sim_args[0]} if len(sim_args) else {}
    chk_stop("liste", fn, "sim_args")


def _sens_check_common(fn, sim_args, cores, metrics=None, check_metrics=True):
    """``sim_args`` als Liste, ``metrics`` als Funktion (``None`` = Standard), ``cores`` ganze Zahl >= 1."""
    _e2_sim_args(sim_args, fn)
    if check_metrics and metrics is not None and not callable(metrics):
        chk_stop("e2.funktion", fn, "metrics")
    return chk_cores(cores, fn)   # seit 1.6.4 höchstens Zahl der Prozessoren, mit Hinweis


def _lev_scalar(rate):
    """Zins als Einzelwert wie R ``c(rate)``: eine ``pandas.Series`` der Länge 1 mit Datum als Index (benannter Wert)
    bleibt benannt und gilt erst ab diesem Datum (davor NA, wie ein ``dict``); sonst ``chk_scalar``."""
    if isinstance(rate, pd.Series) and len(rate) == 1 and not isinstance(rate.index, pd.RangeIndex):
        return rate
    return chk_scalar(rate)


def _lev_check(fn, data, index, rate, expense, spread):
    """Hebelreihe: ``data`` mit date und Indexspalte, Zins, Kosten (R: ``.lev_check``)."""
    chk_df(data, fn, "data")
    index = chk_name1(index, fn, "index")
    chk_cols(data, ["date", index], fn)
    chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    chk_col_nofactor(data, index, fn)
    chk_col_type(data, index, fn, "numerisch")
    r1 = chk_scalar(rate)
    if isinstance(r1, (int, float, np.integer, np.floating)) and not isinstance(r1, (bool, np.bool_)):
        chk_num1(r1, fn, "rate")
    elif isinstance(r1, str) and r1 in [str(c) for c in data.columns]:
        chk_col_nofactor(data, r1, fn)
        chk_col_type(data, r1, fn, "numerisch")
    elif (isinstance(rate, pd.Categorical) or (isinstance(rate, pd.Series) and isinstance(rate.dtype, pd.CategoricalDtype))):
        chk_stop("faktor", fn, "rate")
    chk_num1(expense, fn, "expense")
    chk_num1(spread, fn, "spread")
    # seit 1.6.5: Datum ohne NA und aufsteigend, Index nach dem Auffüllen endlich und > 0, Zinsreihe ohne
    # Lücke (bis 1.6.4 still NaN, 0 bzw. negative Tagesabstände)
    if len(data):
        dt = np.asarray(_ext("data_prep", "_to_date")(data["date"], "data$date")).astype("datetime64[D]")
        if np.isnat(dt).any() or (dt.size > 1 and bool((dt[1:] < dt[:-1]).any())):
            chk_stop("e3.datum", fn)
        idx = _fill_locf(np.asarray(data[index], dtype=np.float64))
        with np.errstate(invalid="ignore"):
            bad = np.flatnonzero(~(np.isfinite(idx) & (idx > 0)))
        if bad.size:
            chk_stop("b2b.index_positiv", fn, index, int(bad[0]) + 1)
        # seit 1.6.7 ohne Rückwärtsfüllen: vor dem ersten Datum bzw. Wert des Zinses kein Wert (Reihe dort NA, Hinweis);
        # danach keine Lücke (bis 1.6.6 galt davor der erste Wert)
        from ._dates import fmt_date
        rt = np.asarray(_ext("backcast", "_resolve_series")(_lev_scalar(rate), data, "rate", vorher=False), dtype=np.float64)
        rt = np.broadcast_to(rt, (len(data),))
        ok = np.flatnonzero(~np.isnan(rt))
        if not ok.size:
            chk_stop("a.mm_luecke", fn, "rate", fmt_date(int(_days(dt[0:1])[0])))
        miss = np.flatnonzero(np.isnan(rt[ok[0]:]))
        if miss.size:
            k = ok[0] + miss[0]
            chk_stop("a.mm_luecke", fn, "rate", fmt_date(int(_days(dt[k:k + 1])[0])))
        if ok[0] > 0:
            from ._util import _message
            _message(chk_msg("kal.stufe_vor", fn, "rate", fmt_date(int(_days(dt[ok[0]:ok[0] + 1])[0])),
                             fmt_date(int(_days(dt[0:1])[0]))))
    return index


def _lev_k0(data, rate):
    """Erste Zeile mit Zins, 0-basiert (seit 1.6.7; davor rechnet die Hebelreihe nicht; R ``.lev_k0``)."""
    rt = np.broadcast_to(np.asarray(_ext("backcast", "_resolve_series")(rate, data, "rate", vorher=False),
                                    dtype=np.float64), (len(data),))
    ok = np.flatnonzero(~np.isnan(rt))
    return int(ok[0]) if ok.size else 0


def _sens_failed(fn, err, n):
    """Fehlgeschlagene Läufe der Studien (seit 1.6.5; R ``.sens_failed``): alle fehlgeschlagen =
    Fehler, sonst Warnung mit Anzahl und Meldungen."""
    txt = _table_msg(err)
    if len(err) == n:
        chk_stop("b2b.alle_fehl", fn, n, txt)
    if err:
        _sw.warn(chk_msg("b2b.teil_fehl", fn, len(err), n, txt), UserWarning, stacklevel=3)


def _metrics_default(metrics):
    return _ext("bootstrap", "bootstrap_study_metrics") if metrics is None else metrics


def _as_series(m):
    if isinstance(m, pd.Series):
        return m
    if isinstance(m, Mapping):
        return pd.Series(dict(m), dtype=np.float64)
    return pd.Series(np.asarray(m, dtype=np.float64))


def _to_date(x, what):
    return np.asarray(_ext("data_prep", "_to_date")(x, what)).astype("datetime64[D]")   # immer datetime64[D]


def _days(d):
    return (np.asarray(d).astype("datetime64[D]") - _EPOCH).astype(np.int64)


def _table_msg(errs):
    """``table(errs)`` als Text ``"<msg> (<n> x); ..."`` (Namen sortiert wie R)."""
    cnt = {}
    for e in errs:
        if e is None:
            continue
        cnt[e] = cnt.get(e, 0) + 1
    from ._r._collate import r_key
    return "; ".join("%s (%d x)" % (k, cnt[k]) for k in sorted(cnt, key=r_key))


def _paste_vec(v):
    """``paste(v, collapse = "/")``."""
    return "/".join(str(s) for s in np.atleast_1d(_fmt.as_character(np.atleast_1d(np.asarray(v)))))


def _is_list_value(v):
    return isinstance(v, (list, tuple, np.ndarray, pd.Series)) and not isinstance(v, str)


def _grid_frame(grid):
    """``expand.grid(grid)`` bzw. data.frame unverändert; Listen-Spalten als object."""
    if isinstance(grid, pd.DataFrame):
        return grid.reset_index(drop=True)
    cols = {}
    for k, v in dict(grid).items():
        vals = list(v) if _is_list_value(v) else [v]
        if any(_is_list_value(e) for e in vals):           # Listen-Spalte
            a = np.empty(len(vals), dtype=object)
            for i, e in enumerate(vals):
                a[i] = e
        elif all(isinstance(e, str) or _isna(e) for e in vals) and any(isinstance(e, str) for e in vals):
            a = np.array([None if _isna(e) else e for e in vals], dtype=object)
        elif all(isinstance(e, (bool, np.bool_)) or _isna(e) for e in vals) and any(isinstance(e, (bool, np.bool_)) for e in vals):
            a = np.array([None if _isna(e) else bool(e) for e in vals], dtype=object)
            if not any(x is None for x in a):
                a = a.astype(bool)
        else:
            a = np.array([_numna(e) for e in vals], dtype=np.float64)
        cols[k] = a
    return _expand_grid(cols)


def _cell(v):
    if isinstance(v, (list, tuple, np.ndarray)):
        return _py(v[0]) if len(v) == 1 else v      # R: Vektor der Länge 1 = Skalar
    return _py(v)


# ─────────────────────────────────────────────────────────────────────────────
# sensitivity_grid
# ─────────────────────────────────────────────────────────────────────────────

@_study_scope
def sensitivity_grid(data, strategy, grid, *, sim_args=None, metrics=None, keep_results=False, cores="auto"):
    """``simulation`` über ein Parameterraster.

    Ruft ``simulation()`` für jede Kombination von ``grid`` auf denselben Daten und derselben Strategie auf und
    sammelt die Kennzahlen in einem DataFrame (eine Zeile je Lauf). Grundlage der speziellen Studien in diesem
    Abschnitt (``sensitivity_rebalancing()``, ``sensitivity_leverage()``).

    Args:
        data, strategy: Wie in ``simulation()``: DataFrame mit Spalte ``date`` und Kursspalten (Niveaus) bzw.
            Strategie aus ``create_strategy()``.
        grid: Benannte Liste von Argumentwerten für ``simulation()``; alle Kombinationen werden gerechnet.
            Parameter der Bausteine werden mit Pfad ``"<Baustein>.<Parameter>"`` angesprochen, z. B.
            ``{"rebalance.unit": ["month", "year"], "rebalance.thresh": [5, 10]}``, ``"dca.value"``,
            ``"tax.rate"``, ``"tax.church_tax"``; Teilbausteine von ``tax_profile()`` mit drei Teilen
            (``"tax.income.marginal_rate"``, ``"tax.income.taxable_income"``, ``"tax.harvest.day"``). Ein Pfad
            baut den Baustein für jeden Lauf neu: Grundwerte aus dem gleichnamigen Baustein in ``sim_args`` (ohne
            ihn die Standardwerte des Konstruktors, z. B. ``dca_plan(value, span)`` braucht dann beide Pfade);
            mehrere Pfade eines Bausteins gelten zusammen. Ohne Punkt sind es Argumente von ``simulation()``
            (``start_value``, ``risk_free``, ``fractions``, ``liquidate``, ``details`` oder ein ganzer Baustein
            als Listen-Spalte). Unbekannte Pfade und die alten Einzelargumente (z. B. ``balance_unit``) ergeben
            einen Fehler mit den möglichen Bausteinen und Parametern. Alternativ ein DataFrame mit einer Zeile je
            Lauf. Listen-Spalten (z. B. ``splits.thresh``) sind erlaubt. ``NA`` lässt das Argument weg
            (Standardwert bzw. Wert aus ``sim_args``).
            Seit 1.6.4 geprüft: benannte Liste oder data.frame ohne Faktorspalten.
        sim_args: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard ``{}``); Werte aus ``grid`` haben
            Vorrang. Argumente von ``simulation()`` außer ``data`` und ``strategy``, also auch Bausteine (z. B.
            ``dca = dca_plan(100, 1)``, ``tax = tax_profile()``) und Pfade zu Parametern der Bausteine
            (``"dca.value"``, siehe ``sensitivity_grid``). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z.
            B. ``dca_value``) ergeben einen Fehler, der den Baustein nennt.
        metrics: Funktion ``SimLevResult -> benannter numerischer Vektor`` (Standard
            ``bootstrap_study_metrics()``).
            Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte
            des Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
        keep_results: Logisch (Standard ``False``): Ergebnisse der Läufe zusätzlich als Attribut ``results``
            zurückgeben.
            Seit 1.6.4 nur TRUE oder FALSE.
        cores: Anzahl Prozesse (Fork auf Unix):
            ``"auto"`` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
            Mit ``"auto"`` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
            die Zahl der Prozesse und der Kern-Threads je Lauf selbst (Planer, gleiche Regel in R, Python
            und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder höherer Priorität), so viele,
            wie der freie Speicher trägt, und nur, wenn die
            Startkosten kleiner sind als der Gewinn (kleine Rechnungen bleiben bei einem Prozess; ohne ``fork``
            (Windows, macOS) immer einer).
            Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit ``cores = 1``, in
            Einheitenreihenfolge.
            Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
            ``"auto"``, nimmt aber höchstens so viele Prozesse (bis 1.6.4 immer so viele ohne Messung; ohne ``fork``
            nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
            In Julia erscheinen Ausgaben, die
            eigene Funktionen (etwa ``metrics``) direkt mit ``println`` schreiben, bei mehreren Aufgaben in der
            Reihenfolge, in der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge). Das Ergebnis
            hängt nicht von cores ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).

    Returns:
        DataFrame: Rasterspalten (Listen-Spalten als Text "a/b"), die Kennzahlen aus ``metrics`` (bei
        ``bootstrap_study_metrics()`` z. B. ``cagr`` als Anteil; mit Sparplan geldgewichtet, XIRR) und, falls ein
        Lauf fehlschlug, eine Spalte ``error`` (Fehlermeldung, Kennzahlen dann ``NA``); schlagen alle Läufe fehl,
        ein Fehler mit den Meldungen der Läufe. Bei ``keep_results = True`` Attribut ``results`` (Liste der
        ``SimLevResult``).

        Warnungen und Hinweise der einzelnen Läufe (z. B. von ``simulation()``) erscheinen seit 1.7.0 nach der
        Studie je Text einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“; Warnungen als
        :class:`SimLevWarning`); die Warnungen stehen zusätzlich im Attribut ``warnings`` (``.attrs``)
        (DataFrame mit ``warning`` und ``count``; fehlt ohne Warnung).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["B"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.004, n))
        st = simlev.create_strategy(A=simlev.asset_config(asset_class="etf", share=0.6), B=simlev.asset_config(asset_class="etf", share=0.4))
        g = simlev.sensitivity_grid(d, st, {"rebalance.unit": ["month", "year"]},
                                    sim_args={"rebalance": simlev.rebalance_plan(span=1)})
        print(g[["rebalance.unit", "cagr", "trades"]])
    """
    _sens_check_sim(data, strategy)
    # grid: DataFrame oder benannte Liste (R nannte unbenannte Elemente "Var1"); seit 1.6.4
    if not isinstance(grid, pd.DataFrame) and not (isinstance(grid, Mapping) and len(grid) > 0 and
                                                   all(isinstance(k, str) and k != "" for k in grid.keys())):
        chk_stop("e2.benannt", "sensitivity_grid", "grid")
    gk = [str(c) for c in grid.columns] if isinstance(grid, pd.DataFrame) else [str(k) for k in grid.keys()]
    if len(set(gk)) != len(gk):
        chk_stop("e2.doppelt", "sensitivity_grid", "grid")
    if isinstance(grid, pd.DataFrame):
        for k in grid.columns:
            chk_col_nofactor(grid, str(k), "sensitivity_grid")
    else:
        for k, v in grid.items():
            if (isinstance(v, pd.Categorical) or (isinstance(v, pd.Series) and isinstance(v.dtype, pd.CategoricalDtype))):
                chk_stop("faktor", "sensitivity_grid", "grid$%s" % k)
    cores = _sens_check_common("sensitivity_grid", sim_args, cores, metrics)
    sim_args = _e2_sim_args(sim_args, "sensitivity_grid")
    keep_results = chk_bool1(keep_results, "sensitivity_grid", "keep_results")
    metrics = _metrics_default(metrics)
    design = _grid_frame(grid)
    if not len(design):
        chk_stop("rs.raster_leer", "sensitivity_grid")
    from ._sim_blocks import _sim_check_names
    _sim_check_names([str(k) for k in design.columns], "sensitivity_grid")   # Argumente bzw. Pfade wie "dca.value"
    sim_args = _args_set({}, sim_args, "sensitivity_grid")
    simulation = _simulation()

    def run(i):
        a = {}
        for k in design.columns:
            a[k] = _cell(design[k].iloc[i])
        a = {k: v for k, v in a.items() if not (not _is_list_value(v) and _isna(v))}
        try:
            args = _args_set(sim_args, a, "sensitivity_grid")
            res = simulation(data, strategy, **args)
        except Exception as e:  # noqa: BLE001
            return {"m": None, "err": _cond_msg(e), "res": None}
        return {"m": _as_series(metrics(res)), "err": None, "res": res if keep_results else None}
    # seit 1.6.7: Hinweise und Warnungen der Läufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
    out = list(_par_lapply(list(range(len(design))), lambda i: _lauf_sammeln(run, i), cores))
    ww = _laeufe_ausgeben(out)
    out = [o["v"] for o in out]
    okm = [o["m"] for o in out if o["m"] is not None]
    if not okm:
        _sens_failed("sensitivity_grid", [o["err"] for o in out], len(out))   # Fehler (Tabelle seit 1.6.5)
    # seit 1.6.4 (wie bootstrap_study): Namen der Kennzahlen eindeutig, nicht leer und keine
    # Spalte des Rasters bzw. error; geprüft nach dem Rechnen, bei jedem cores gleich (R: gleiche Prüfung)
    for m in okm:
        chk_kennzahlen(list(m.index), len(m), [str(k) for k in design.columns] + ["error"], "sensitivity_grid")
    mnames = [str(k) for k in okm[0].index]
    M = np.array([[_NAN] * len(mnames) if o["m"] is None else [float(o["m"][k]) if k in o["m"].index else _NAN for k in mnames]
                  for o in out], dtype=np.float64).reshape(len(out), len(mnames))
    cols = {}
    for k in design.columns:
        col = design[k].to_numpy()
        if col.dtype == object and any(_is_list_value(v) for v in col):
            col = np.array([_paste_vec(v) for v in col], dtype=object)
        cols[k] = col
    for j, k in enumerate(mnames):
        cols[k] = M[:, j]
    errs = np.array([o["err"] for o in out], dtype=object)
    cols["error"] = errs
    tab = pd.DataFrame(cols)
    if all(e is None for e in errs):
        tab = tab.drop(columns="error")
    if keep_results:
        tab.attrs["results"] = [o["res"] for o in out]
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# ─────────────────────────────────────────────────────────────────────────────
# Ergebnisklassen
# ─────────────────────────────────────────────────────────────────────────────

def _all_equal_num(t, c):
    """``isTRUE(all.equal(t, c))`` für numerische Vektoren."""
    from ._r.linalg import all_equal_numeric
    return all_equal_numeric(np.asarray(t, dtype=np.float64), np.asarray(c, dtype=np.float64)) is True


class _RFrame(pd.DataFrame, _PrintFormat):
    """data.frame mit R-Klasse und eigener Druckausgabe."""

    _metadata = []

    @property
    def _constructor(self):
        return pd.DataFrame

    def format(self):  # pragma: no cover - Unterklassen
        return pd.DataFrame.__repr__(self)

    def __repr__(self):
        return self.format()

    def __str__(self):
        return self.format()


class SimLevSensitivity(_RFrame):
    """Ergebnis von :func:`sensitivity_rebalancing` / :func:`sensitivity_leverage` (R-Klasse ``SimLevSensitivity``).

    ``print(x)`` zeigt die wichtigsten Kennzahlen und seit 1.7.0 auch eigene Kennzahlen aus ``metrics`` (vier gültige
    Stellen); den optimalen Hebel rechnet es aus den vorhandenen Zeilen. ``simlev.plot(x, metric="cagr")`` zeichnet
    die Spalte ``metric`` (eine Kennzahl-Spalte der Tabelle; ein anderer Name ist ein Fehler, der die möglichen Namen
    nennt): bei Hebeltabellen als Linie mit Punkten über dem Hebel, bei Rebalancing-Tabellen als waagrechte Balken je
    Variante. ``cagr``, ``ttwror``, ``max_drawdown`` und ``avg_drawdown`` stehen in Prozent (mal 100), alle anderen
    Spalten in ihrer eigenen Einheit. Bei Hebeltabellen markiert eine gepunktete Linie den besten Wert, nur bei
    Kennzahlen mit Richtung (größer besser: Maximum, z. B. ``cagr``, ``sharpe``; kleiner besser: Minimum, z. B.
    ``max_drawdown``, ``ulcer_index``; beschriftet), ohne feste Richtung keine Linie.
    """

    r_class = ("SimLevSensitivity", "data.frame")

    def format(self):
        x = self
        # seit 1.6.7 auch eigene Kennzahlen aus metrics (allgemeines Format, 4 gültige Stellen)
        eigen = [c for c in x.columns if c not in _SENS_STRUKTUR and c not in _SENS_STANDARD]
        keep = [c for c in ("frequency", "offset", "band", "band_type", "leverage", "cagr", "ttwror", "max_drawdown",
                            "sharpe", "ulcer_index", "taxes", "trades") if c in x.columns] + eigen
        y = pd.DataFrame({c: x[c].to_numpy() for c in keep})
        for k in eigen:
            if y[k].dtype.kind in "iuf":
                y[k] = _fmt_vec("%.4g", y[k].to_numpy(dtype=np.float64))
        out = []
        if "cagr" in y.columns and "ttwror" in y.columns and _all_equal_num(y["cagr"], y["ttwror"]):
            y = y.drop(columns="ttwror")
        if "band_type" in y.columns:
            band = y["band"].to_numpy(dtype=np.float64) if "band" in y.columns else None
            btv = y["band_type"].to_numpy()
            sel = btv if band is None else btv[~np.isnan(band)]
            bt = list(dict.fromkeys(_py(v) for v in sel))
        else:
            bt = []
        if "band_type" in y.columns and len(bt) <= 1:
            y = y.drop(columns="band_type")
            if len(bt) == 1:
                out.append("Toleranzbänder: %s\n" % ("relativ (% des Zielgewichts)" if bt[0] == "relative"
                                                          else "absolut (Prozentpunkte)"))
        if "band" in y.columns:
            b = y["band"].to_numpy(dtype=np.float64)
            fb = np.atleast_1d(_fmt.format(b))
            y["band"] = np.array(["-" if np.isnan(b[i]) else str(fb[i]) for i in range(b.size)], dtype=object)
        if "offset" in y.columns and np.isnan(y["offset"].to_numpy(dtype=np.float64)).all():
            y["offset"] = np.array([None] * len(y), dtype=object)
        for k in [c for c in ("cagr", "ttwror", "max_drawdown") if c in y.columns]:
            y[k] = _fmt_vec("%.2f %%", 100 * y[k].to_numpy(dtype=np.float64))
        for k in [c for c in ("sharpe", "ulcer_index") if c in y.columns]:
            y[k] = _fmt_vec("%.3f", y[k].to_numpy(dtype=np.float64))
        for k in [c for c in ("taxes", "trades") if c in y.columns]:
            y[k] = _fmt_vec("%.1f", y[k].to_numpy(dtype=np.float64))
        types = {"offset": "logical"} if "offset" in y.columns and y["offset"].dtype == object \
            and all(v is None for v in y["offset"]) else None
        out.append(_fmt.print_data_frame(y, row_names=False, types=types) + "\n")
        if "cagr" in y.columns:
            out.append("cagr: mit Sparplan geldgewichtet (XIRR), sonst CAGR des Depotwerts\n")
        # seit 1.6.7: Hebel mit Knock-out (Totalverlust, cagr -1)
        if "knockout" in x.columns and x["knockout"].to_numpy(dtype=bool).any():
            kom = x["knockout"].to_numpy(dtype=bool)
            out.append(_fmt.sprintf("Knock-out (Totalverlust, cagr -100 %%): Hebel %s\n",
                                    ", ".join(_fmt.format(x["leverage"].to_numpy(dtype=np.float64)[kom]))))
        if "leverage" in x.columns:
            # seit 1.6.7 aus den vorhandenen Zeilen (bis 1.6.6 der Wert beim Erzeugen, auch für eine Auswahl)
            out.append(_fmt.sprintf("Optimaler Hebel: CAGR %.2f, Sharpe %.2f\n", _lev_opt1(x, "cagr"),
                                    _lev_opt1(x, "sharpe")))
            # seit 1.6.5: Gleichstand benennen
            for k in [c for c in ("cagr", "sharpe") if c in x.columns]:
                if _lev_best(x[k].to_numpy(dtype=np.float64))[1] == 1:
                    out.append(chk_msg("b2b.lev_gleichauf_druck", k) + "\n")
        return "".join(out)[:-1]

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def _plot_sens(x, metric="cagr"):
    """``plot.SimLevSensitivity`` (SVG): Kennzahl nach Hebel (Linie) bzw. je Rebalancing-Variante (Balken).

    Liefert ``(svg, data)``: ``leverage`` (``leverage``, ``value``) bzw. ``variants`` (``label``, ``value``);
    ``value`` ist die Kennzahl unskaliert wie im Ergebnis (Anteile, nicht ×100).
    """
    _sens_metric_check(x, metric, "plot.SimLevSensitivity")   # seit 1.6.7
    kind = x.attrs.get("kind", "grid")
    sc = 100 if metric in ("cagr", "ttwror", "max_drawdown", "avg_drawdown") else 1
    raw = np.array([_num1(v) for v in x[metric].tolist()], dtype=np.float64)
    y = sc * raw
    f = _res_fig(720, 460)
    if kind == "leverage":
        lv = np.array([_num1(v) for v in x["leverage"].tolist()], dtype=np.float64)
        p = _res_panel(f, 70, 40, 620, 360, _res_range(lv), _res_range(y), title="%s nach Hebel" % metric,
                       xlab="Hebel", ylab=metric)
        _res_line(f, p, lv, y)
        _res_points(f, p, lv, y)
        # seit 1.6.7 nur bei Kennzahlen mit Richtung: Maximum bzw. Minimum, beschriftet (bis 1.6.6 immer Maximum)
        j, r = _sens_best_line(raw, metric)
        if j > 0:
            _res_vline(f, p, float(lv[j - 1]), width=1, dash="2,3")
            _res_text(f, _res_tx(p, float(lv[j - 1])), p.y0 - 3, "Maximum" if r == 0 else "Minimum", size=10,
                      color="#B5562B")
        data = {"leverage": pd.DataFrame({"leverage": lv, "value": raw})}
    else:
        n = len(y)
        lab = []
        for fr, b, o in zip(x["frequency"].tolist(), x["band"].tolist(), x["offset"].tolist()):
            lab.append(" ".join([str(fr), "" if _isna(b) else "±" + _fmt.as_character(_py(b)),
                                 "" if _isna(o) else "-" + _fmt.as_character(_py(o)) + "d"]))
        lo, hi = _res_range(np.concatenate([[0.0], y]))
        p = _res_panel(f, 160, 40, 530, 380, (lo, hi), (0.5, n + 0.5), title="Rebalancing-Varianten: %s" % metric,
                       xlab=metric, yticks=[float(i) for i in range(1, n + 1)], yticklabels=lab[::-1], grid=False)
        for i, v in enumerate(y[::-1].tolist(), start=1):
            if np.isfinite(v):
                _res_rect(f, p, 0.0, i - 0.35, v, i + 0.35)
        data = {"variants": pd.DataFrame({"label": lab, "value": raw})}
    return _res_finish(f), data


def _num1(v):
    v = _py(v)
    return _NA if v is None else float(v)


def _near_eq(a, b, tol=1e-12):
    """Vergleich mit Toleranz (seit 1.6.5; R ``.near_eq``): gleich, wenn
    |a - b| <= tol * max(1, |a|, |b|); seit 1.6.7 im Kern (core/slc_num.h über research_vec op 39), NA als falsch."""
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    shape = np.broadcast_shapes(a.shape, b.shape)
    aa = np.broadcast_to(a, shape).ravel()
    bb = np.broadcast_to(b, shape).ravel()
    out = np.empty(aa.size)
    _cext.research_vec(39, np.ascontiguousarray(np.concatenate([aa, bb])),
                       np.array([6.0, float(aa.size), float(bb.size), float(tol)]), out)
    e = (out == 1.0).reshape(shape)
    return e[()] if shape == () else e


def _ls_summary(adv):
    """Kennzahlen von planning_lumpsum_vs_dca aus den Vorsprüngen (R ``.ls_summary``, seit 1.6.5 eigene Funktion;
    seit 1.6.7 im Kern, research_vec op 40)."""
    adv = np.ascontiguousarray(np.asarray(adv, dtype=np.float64).ravel())
    o = np.empty(6)
    _cext.research_vec(40, adv, np.array([float(adv.size), 1e-12]), o)
    if o[5] != 0:
        raise ValueError("missing value where TRUE/FALSE needed")
    return pd.Series({"win_rate": o[0], "mean_advantage": o[1], "median_advantage": o[2], "mlsa": o[3], "mlsd": o[4]},
                     dtype=np.float64)


class SimLevLumpSum(_RFrame):
    """Ergebnis von :func:`planning_lumpsum_vs_dca` (R-Klasse ``SimLevLumpSum``).

    ``print(x)`` zeigt die Zahl der Starttermine, Betrag, Monatsraten und Horizont, den Anteil der Starttermine, an
    denen die Einmalanlage vorn liegt, Mittel und Median des Vorsprungs sowie MLSA und MLSD in Prozent; die Kennzahlen
    kommen aus den vorhandenen Zeilen.
    """

    r_class = ("SimLevLumpSum", "data.frame")

    def format(self):
        # seit 1.6.5: Kennzahlen aus den vorhandenen Zeilen (wie R und Julia)
        s = _ls_summary(self["advantage"].to_numpy(dtype=np.float64))
        st = self.attrs["settings"]
        # seit 1.6.5: Betrag unter 1 mit %.15g
        amt = _fmt.sprintf("%.15g", float(st["amount"])) if float(st["amount"]) < 1 else \
            str(_fmt.formatC(st["amount"], format="f", digits=0, big_mark=" "))
        out = [_fmt.sprintf("Lump Sum vs. DCA: %d Starttermine, %s in %d Monatsraten, Horizont %g Jahre\n",
                            len(self), amt, st["months"], st["horizon"])]
        out.append(_fmt.sprintf("  Einmalanlage vorn:          %.1f %% der Starttermine\n", 100 * s["win_rate"]))
        out.append(_fmt.sprintf("  Vorsprung Mittel / Median:  %+.2f %% / %+.2f %%\n", 100 * s["mean_advantage"],
                                100 * s["median_advantage"]))
        out.append(_fmt.sprintf("  MLSA (wenn vorn):           %+.2f %%\n", 100 * s["mlsa"]))
        out.append(_fmt.sprintf("  MLSD (wenn hinten):         %+.2f %%\n", 100 * s["mlsd"]))
        return "".join(out)[:-1]


# ─────────────────────────────────────────────────────────────────────────────
# Rebalancing
# ─────────────────────────────────────────────────────────────────────────────

_FREQ = {"monthly": ("month", 1), "bimonthly": ("month", 2), "quarterly": ("quarter", 1),
         "four_monthly": ("month", 4), "semiannual": ("month", 6), "yearly": ("year", 1)}


def _vec(v):
    if v is None:
        return None
    if isinstance(v, (list, tuple, np.ndarray, pd.Series)):
        return [_py(e) for e in (v.tolist() if hasattr(v, "tolist") else v)]
    return [_py(v)]


@_study_scope
def sensitivity_rebalancing(data, strategy, *, frequencies=None, offsets=None, bands=_NAN,
                            band_type=("absolute", "relative"), include_none=True, sim_args=None, metrics=None,
                            cores="auto"):
    """Rebalancing-Sensitivität.

    Vergleicht Rebalancing-Frequenzen, Versatz vor dem Periodenende und Toleranzbänder (absolut oder relativ) für
    eine Strategie, wie die Rebalancing-Sensitivity von testfol.io. Jede Kombination aus ``frequencies``,
    ``offsets`` und ``bands`` wird mit ``simulation()`` (``rebalance = rebalance_plan(...)``) gerechnet. Bänder
    werden an den Kalenderterminen der jeweiligen Frequenz geprüft. Termine an Tagen ohne
    Handel (bei Handelstagsdaten z. B. Wochenenden) gelten wie in ``simulation()`` am nächsten Handelstag (am
    Monatsende am vorigen); handelt eine Anlage am Termin nicht, handelt sie an ihrem nächsten eigenen Handelstag.

    Args:
        data, strategy: Wie in ``simulation()``: DataFrame mit Spalte ``date`` und Kursspalten (Niveaus) bzw.
            Strategie aus ``create_strategy()``.
        frequencies: Benannte Liste von ``[unit, span]`` mit ``unit`` "month", "quarter" oder "year" und ``span``
            = Anzahl Einheiten zwischen den Terminen (``unit`` und ``span`` von ``rebalance_plan()``). Standard:
            monatlich, zweimonatlich, quartalsweise, viermonatlich, halbjährlich, jährlich (Namen monthly,
            bimonthly, quarterly, four_monthly, semiannual, yearly).
            Seit 1.6.4 geprüft: benannte Liste, je Eintrag Einheit und Abstand; seit 1.6.5 auch die Werte (Einheit
            aus den drei Namen, Abstand ganze Zahl ≥ 1 bis zur Obergrenze von ``rebalance_plan()``).
        offsets: Numerischer Vektor: Kalendertage vor dem Ende des Monats, Dreimonatsblocks bzw. Jahres, in dem
            der Termin liegt (0 = letzter Tag; ``rebalance_plan(anchor = "end", days = offset + 1)``). ``None``
            (Standard) rebalanciert am Periodenanfang.
            Seit 1.6.4 ganze Zahlen ≥ 0.
        bands: Toleranzbänder in Prozent (5 = 5 Prozent); ``NA`` (Standard) = an jedem Termin rebalancieren.
            Mehrere Werte, auch gemischt mit ``NA``, sind möglich.
            Seit 1.6.4 Werte ≥ 0 oder NA.
        band_type: "absolute" (Standard; Prozentpunkte Abweichung vom Zielgewicht) oder "relative" (Prozent des
            Zielgewichts), siehe ``thresh_type`` von ``rebalance_plan()``.
        include_none: Logisch (Standard ``True``): zusätzlich einen Lauf ohne Rebalancing (Zeile ``frequency =
            "none"``).
            Seit 1.6.4 nur TRUE oder FALSE.
        sim_args: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard ``{}``): Argumente von
            ``simulation()`` außer ``data`` und ``strategy``, also auch Bausteine (z. B. ``dca = dca_plan(100,
            1)``, ``tax = tax_profile()``) und Pfade zu Parametern der Bausteine (``"dca.value"``, siehe
            ``sensitivity_grid``). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. ``dca_value``)
            ergeben einen Fehler, der den Baustein nennt. Ein ``rebalance = rebalance_plan(...)`` in ``sim_args``
            liefert die Grundwerte (z. B. ``start``, ``event_col``); Frequenz, Versatz und Band setzt die Funktion
            je Lauf über die Pfade ``"rebalance.unit"``, ``"rebalance.span"``, ``"rebalance.anchor"``,
            ``"rebalance.days"``, ``"rebalance.thresh"`` und ``"rebalance.thresh_type"``; der Lauf ohne
            Rebalancing setzt ``rebalance = None``.
        metrics: Funktion ``SimLevResult -> benannter numerischer Vektor`` (Standard
            ``bootstrap_study_metrics()``).
            Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte
            des Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
        cores: Anzahl Prozesse (Fork auf Unix):
            ``"auto"`` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
            Mit ``"auto"`` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
            die Zahl der Prozesse und der Kern-Threads je Lauf selbst (Planer, gleiche Regel in R, Python
            und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder höherer Priorität), so viele,
            wie der freie Speicher trägt, und nur, wenn die
            Startkosten kleiner sind als der Gewinn (kleine Rechnungen bleiben bei einem Prozess; ohne ``fork``
            (Windows, macOS) immer einer).
            Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit ``cores = 1``, in
            Einheitenreihenfolge.
            Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
            ``"auto"``, nimmt aber höchstens so viele Prozesse (bis 1.6.4 immer so viele ohne Messung; ohne ``fork``
            nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
            In Julia erscheinen Ausgaben, die
            eigene Funktionen (etwa ``metrics``) direkt mit ``println`` schreiben, bei mehreren Aufgaben in der
            Reihenfolge, in der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge). Das Ergebnis
            hängt nicht von cores ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).

    Returns:
        DataFrame der Klasse ``SimLevSensitivity`` mit den Spalten ``frequency``, ``offset``, ``band``,
        ``band_type`` und den Kennzahlen aus ``metrics``; fehlgeschlagene Läufe fehlen (seit 1.6.5 mit einer
        Warnung mit Anzahl und Meldungen; schlagen alle fehl, ein Fehler). Attribut ``kind =
        "rebalancing"``. Ausgabe und Grafik über ``print()`` und ``plot()``. Mit Sparplan (``sim_args``) ist
        ``cagr`` geldgewichtet (XIRR); ``print()`` weist darauf hin.

        Warnungen und Hinweise der einzelnen Läufe (z. B. von ``simulation()``) erscheinen seit 1.7.0 nach der
        Studie je Text einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“; Warnungen als
        :class:`SimLevWarning`); die Warnungen stehen zusätzlich im Attribut ``warnings`` (``.attrs``)
        (DataFrame mit ``warning`` und ``count``; fehlt ohne Warnung).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["A"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["B"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.004, n))
        st = simlev.create_strategy(A=simlev.asset_config(asset_class="etf", share=0.6), B=simlev.asset_config(asset_class="etf", share=0.4))
        print(simlev.sensitivity_rebalancing(d, st, frequencies={"monthly": ["month", 1], "yearly": ["year", 1]},
                                             bands=[np.nan, 5]))
    """
    _e5_choice(band_type, ("absolute", "relative"), "sensitivity_rebalancing", "band_type")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    band_type = _match_arg(band_type, ("absolute", "relative"), "band_type")
    frequencies = _FREQ if frequencies is None else frequencies
    fn = "sensitivity_rebalancing"
    _sens_check_sim(data, strategy)
    if not (isinstance(frequencies, Mapping) and len(frequencies) > 0 and
            all(isinstance(k, str) and k != "" for k in frequencies.keys())):
        chk_stop("e2.benannt", fn, "frequencies")
    for k, f in frequencies.items():
        if not isinstance(f, (list, tuple, np.ndarray, pd.Series)) or len(f) != 2:
            chk_stop("e2.frequenz", fn, k)
    # seit 1.6.5: Einheit und Abstand vorab (bis 1.6.4 fehlten solche Läufe still bzw.
    # Rohfehler "could not convert string to float")
    from ._sim_blocks import _blk_span_max
    for k, f in frequencies.items():
        u, sp = _py(list(f)[0]), _py(list(f)[1])
        uok = isinstance(u, str) and u in ("month", "quarter", "year")
        hi = _blk_span_max(u) if uok else 2147483647
        try:
            spv = float(sp) if not isinstance(sp, bool) else float("nan")
        except (TypeError, ValueError):
            spv = float("nan")
        if not uok or not np.isfinite(spv) or spv != np.trunc(spv) or spv < 1 or spv > hi:
            chk_stop("b2b.frequenz_wert", fn, k, chk_fmt(hi))
    if offsets is not None:
        ov = _vec(offsets)
        if not (ov and all(isinstance(z, (int, float)) and not isinstance(z, bool) and np.isfinite(z)
                           and z == np.trunc(z) and z >= 0 for z in ov)):
            chk_stop("ganz_vektor", fn, "offsets", chk_range_text(lo=0))
    bv = _vec(bands)
    num_b = [z for z in bv if not _isna(z)]
    if not (bv and all(isinstance(z, (int, float)) and not isinstance(z, bool) for z in num_b)
            and all(np.isfinite(z) and z >= 0 for z in num_b)):
        chk_stop("e2.zahlen_na", fn, "bands", chk_range_text(lo=0))
    include_none = chk_bool1(include_none, fn, "include_none")
    cores = _sens_check_common(fn, sim_args, cores, metrics)
    sim_args = _e2_sim_args(sim_args, fn)
    sim_args = _args_set({}, sim_args, "sensitivity_rebalancing")
    metrics = _metrics_default(metrics)
    rows = []
    offs = [_NAN] if offsets is None else _vec(offsets)
    bnds = _vec(bands)
    for fn, f in dict(frequencies).items():
        f = list(f)
        for off in offs:
            for b in bnds:
                # Rebalancing über Pfade: weitere Angaben eines rebalance_plan() aus sim_args bleiben erhalten
                a = {"rebalance.unit": str(f[0]), "rebalance.span": float(f[1]), "rebalance.thresh_type": band_type}
                if not _isna(off):
                    a["rebalance.anchor"] = "end"
                    a["rebalance.days"] = off + 1
                if not _isna(b):
                    a["rebalance.thresh"] = b
                rows.append({"label": (fn, _numna(off), _numna(b), band_type),
                             "args": a})
    if include_none:
        rows.append({"label": ("none", _NAN, _NAN, None), "args": {"rebalance": None}})
    simulation = _simulation()

    def run(i):
        try:
            args = _args_set(sim_args, rows[i]["args"], "sensitivity_rebalancing")
            res = simulation(data, strategy, **args)
        except Exception as e:  # noqa: BLE001
            return _cond_msg(e)
        return _as_series(metrics(res))
    out = list(_par_lapply(list(range(len(rows))), lambda i: _lauf_sammeln(run, i), cores))   # seit 1.6.7 gesammelt
    ww = _laeufe_ausgeben(out)
    out = [o["v"] for o in out]
    ok = [not isinstance(o, str) for o in out]
    # seit 1.6.5 (b): einzelne fehlgeschlagene Läufe mit Warnung (bis 1.6.4 fehlten sie still)
    _sens_failed("sensitivity_rebalancing", [o for o in out if isinstance(o, str)], len(out))
    good = [o for o, k in zip(out, ok) if k]
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und keine feste Spalte
    for m in good:
        chk_kennzahlen(list(m.index), len(m), ["frequency", "offset", "band", "band_type"], "sensitivity_rebalancing")
    mnames = [str(k) for k in good[0].index]
    lab = [r["label"] for r, k in zip(rows, ok) if k]
    cols = {"frequency": np.array([l_[0] for l_ in lab], dtype=object),
            "offset": np.array([l_[1] for l_ in lab], dtype=np.float64),
            "band": np.array([l_[2] for l_ in lab], dtype=np.float64),
            "band_type": np.array([l_[3] for l_ in lab], dtype=object)}
    M = np.array([g.to_numpy(dtype=np.float64) for g in good], dtype=np.float64)
    for j, k in enumerate(mnames):
        cols[k] = M[:, j]
    tab = SimLevSensitivity(cols)
    tab.attrs["kind"] = "rebalancing"
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# ─────────────────────────────────────────────────────────────────────────────
# Lump Sum vs. DCA
# ─────────────────────────────────────────────────────────────────────────────

def _seq_date_2nd(s, by):
    """``seq.Date(s, by = "<k> <einheit>", length.out = 2)[2]`` (POSIXlt-Normalisierung; seit 1.6.7 C-Kern
    ``sl_kal_seq_month``)."""
    from ._util import _kal_seq_month
    parts = by.split(" ")
    unit = parts[-1]
    k = int(float(parts[0])) if len(parts) > 1 else 1
    z = _kal_seq_month(_days(np.array([s])), k, "year" if unit.startswith("year") else "month")[0]
    return np.datetime64(int(z), "D")


def _r_num_str(x):
    return str(_fmt.as_character(np.array([float(x)]))[0])


def _report_get(rep, a, key):
    r = rep[a]
    v = r[key] if isinstance(r, Mapping) or hasattr(r, "__getitem__") else getattr(r, key)
    return np.asarray(v, dtype=np.float64)


@_study_scope
def planning_lumpsum_vs_dca(data, strategy, *, amount=10000, months=12, horizon=10, step=1, sim_args=None, cores="auto",
                            cash_rate=0):
    """Einmalanlage gegen gestreckten Einstieg (Lump Sum vs. DCA).

    Vergleicht für rollierende Starttermine (jeweils am Monatsersten) die sofortige Anlage eines Betrags mit einem
    Einstieg in ``months`` gleichen Monatsraten. Verglichen wird das Vermögen nach ``horizon`` Jahren.

    Args:
        data, strategy: Wie in ``simulation()``: DataFrame mit Spalte ``date`` und Kursspalten (Niveaus) bzw.
            Strategie aus ``create_strategy()``.
        amount: Anlagebetrag in Währungseinheiten (Standard 10000); bei DCA in ``months`` Raten von ``amount /
            months`` aufgeteilt.
            Seit 1.6.4 eine Zahl > 0.
        months: Anzahl Monatsraten des gestreckten Einstiegs (Standard 12).
            Seit 1.6.4 eine ganze Zahl ≥ 1.
            Seit 1.6.4 höchstens 1200; seit 1.6.5 höchstens 12 * ``horizon``.
        horizon: Vergleichshorizont in Jahren ab Start (Standard 10).
            Seit 1.6.4 eine ganze Zahl ≥ 1.
            Seit 1.6.4 höchstens 100.
        step: Jeder wievielte mögliche Starttermin verwendet wird (Standard 1 = jeder Monat; 12 = jährlich).
            Seit 1.6.4 eine ganze Zahl ≥ 1.
        sim_args: Benannte Liste weiterer Argumente für ``simulation()`` (z. B. ``tax = tax_profile()``):
            Argumente von ``simulation()`` außer ``data`` und ``strategy``, also auch Bausteine (z. B. ``dca =
            dca_plan(100, 1)``, ``tax = tax_profile()``) und Pfade zu Parametern der Bausteine (``"dca.value"``,
            siehe ``sensitivity_grid``). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. ``dca_value``)
            ergeben einen Fehler, der den Baustein nennt. ``start_value`` und ``dca`` (auch Pfade ``"dca.*"`` und
            die alten ``dca_*``) setzt die Funktion selbst (in ``sim_args`` ein Fehler).
        cores: Anzahl Prozesse (Fork auf Unix):
            ``"auto"`` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
            Mit ``"auto"`` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
            die Zahl der Prozesse und der Kern-Threads je Lauf selbst (Planer, gleiche Regel in R, Python
            und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder höherer Priorität), so viele,
            wie der freie Speicher trägt, und nur, wenn die
            Startkosten kleiner sind als der Gewinn (kleine Rechnungen bleiben bei einem Prozess; ohne ``fork``
            (Windows, macOS) immer einer).
            Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit ``cores = 1``, in
            Einheitenreihenfolge.
            Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
            ``"auto"``, nimmt aber höchstens so viele Prozesse (bis 1.6.4 immer so viele ohne Messung; ohne ``fork``
            nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
            In Julia erscheinen Ausgaben, die
            eigene Funktionen (etwa ``metrics``) direkt mit ``println`` schreiben, bei mehreren Aufgaben in der
            Reihenfolge, in der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge). Das Ergebnis
            hängt nicht von cores ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).
        cash_rate: Zins auf den noch nicht gezahlten Betrag des Sparplans in Prozent p. a. (seit 1.7.0; Prozent-
            Konvention wie in ``simulation()``, Standard 0 = kein Zins). Der noch nicht angelegte Betrag wächst je
            Kalendertag mit (1 + cash_rate/100)^(1/365,25); die Zinsen werden mit der letzten Rate angelegt (danach
            ist alles angelegt wie bei der Einmalanlage), ohne Steuer. Zins auf Geld im Depot beider Läufe:
            ``sim_args = {"cash_rate": …}``.

    Returns:
        DataFrame der Klasse ``SimLevLumpSum`` mit einer Zeile je Start: ``start`` (Datum), ``lump_sum`` und
        ``dca`` (Endvermögen nach ``horizon`` Jahren in Währungseinheiten), ``advantage`` (Lump Sum / DCA - 1, als
        Anteil) und ``exact`` (logisch: DCA-Depot exakt über Stückzahlen fortgeschrieben, siehe oben). Attribut
        ``summary``: ``win_rate`` (Anteil der Starttermine mit Vorsprung der Einmalanlage), ``mean_advantage``,
        ``median_advantage``, ``mlsa`` (mittlerer Vorsprung bei Gewinn) und ``mlsd`` (mittlerer Rückstand bei
        Verlust), alle als Anteil; Attribut ``settings``.

        Warnungen und Hinweise der einzelnen Läufe (z. B. von ``simulation()``) erscheinen seit 1.7.0 nach der
        Studie je Text einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“; Warnungen als
        :class:`SimLevWarning`); die Warnungen stehen zusätzlich im Attribut ``warnings`` (``.attrs``)
        (DataFrame mit ``warning`` und ``count``; fehlt ohne Warnung).

    Details:
        Die Einmalanlage wird über den ganzen Horizont mit ``simulation()`` gerechnet, der gestreckte Einstieg
        über die ``months`` Monate der Einstiegsphase (Sparplan). Danach wird das DCA-Depot fortgeschrieben:

        - exakt: Handelt die Strategie nach der Einstiegsphase nicht mehr (in der Einmalanlage bleibt die
          Stückzahl jedes Assets bis zum Horizont gleich, z. B. Buy-and-Hold ohne Rebalancing, ohne Steuern), hält
          auch das DCA-Depot seine Stückzahlen: Endwert = Summe der Stückzahlen am Ende der Einstiegsphase x Kurs
          am Horizont plus Cash. Jedes Asset behält so seine eigenen Gewichte.
        - Näherung: Sonst (Rebalancing, Signale, Steuern mit Vorabpauschale oder Kosten, die Stück verkaufen)
          wächst das DCA-Depot mit dem zeitgewichteten Index der Einmalanlage (``result_index()``), als hätte es
          ab dem Ende der Einstiegsphase deren Gewichte; mit Steuern (``tax = tax_profile()``) erscheint dazu eine
          Warnung.

        Welche Variante verwendet wurde, steht je Start in der Spalte ``exact``. Für Fonds-Wrapper
        (``asset_config(wrapper = )``) ist der Kurs der Anteilswert aus ``wrapper_nav()`` im Fenster der
        Einmalanlage, wie ihn ``simulation()`` rechnet.

        Mit ``sim_args = {"liquidate": True}`` ohne Steuern, Ordergebühr und Spread kostet die Liquidation nichts;
        ihr Tag zählt dann nicht zur Prüfung der Stückzahlen, und das DCA-Depot wird exakt fortgeschrieben (seit
        1.7.0; bis 1.6.6 stets die Näherung).

        Mit ``liquidate = TRUE`` und Kosten (Näherung) liquidiert seit 1.7.0 nur die Einmalanlage am Horizont; der
        Sparplan-Lauf liquidiert nicht schon am Ende der Einstiegsphase (bis 1.6.6 zählten die Kosten der Liquidation
        für das DCA-Depot doppelt, einmal dort und einmal im Index der Einmalanlage).

        Als Starttermine dienen alle Monatserste des Kalenders ab dem ersten Datentag, nach denen noch ``horizon``
        Jahre Daten folgen (seit 1.7.0; bis 1.6.6 nur Monatserste, die als Zeile in ``data`` vorkommen, auf
        Handelstagsdaten also nie im Januar oder Mai). Beide Läufe beginnen am ersten Handelstag ab dem Ersten
        (Zeile mit einem Kurs der Strategie, im selben Monat); die Spalte ``start`` nennt den Monatsersten.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 2190
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["ETF"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        ld = simlev.planning_lumpsum_vs_dca(d, simlev.create_strategy(ETF=simlev.asset_config(asset_class="etf")),
                                            amount=12000, months=12, horizon=3, step=6)
        print(ld.head())
    """
    fn = "planning_lumpsum_vs_dca"
    _sens_check_sim(data, strategy)
    amount = chk_num1(amount, fn, "amount", lo=0, lo_open=True)   # seit 1.6.4
    months = chk_int1(months, fn, "months")
    horizon = chk_int1(horizon, fn, "horizon")
    # seit 1.6.4 Obergrenzen: Laufzeiten bis 100 Jahre (months in Monaten)
    chk_max(months, SL_MAX_MONATE, fn, "months")
    chk_max(horizon, SL_MAX_JAHRE, fn, "horizon")
    # seit 1.6.5: Einstiegsphase höchstens so lang wie der Horizont (bis 1.6.4 Rohfehler IndexError)
    if months > 12 * horizon:
        chk_stop("b2b.months_horizont", fn, int(months), int(horizon))
    step = chk_int1(step, fn, "step")
    # seit 1.6.7: Zins auf den noch nicht gezahlten Betrag des Sparplans (Prozent p. a., Konvention wie simulation())
    cash_rate = 0 if cash_rate is None else chk_scalar(cash_rate)
    cash_rate = chk_num1(cash_rate, fn, "cash_rate", lo=-100, lo_open=True)
    if 0 < cash_rate < 0.05:
        _sw.warn(chk_msg("e.prozent_anteil", fn, "cash_rate", r_format1(cash_rate), r_format1(cash_rate),
                         r_format1(cash_rate * 100)), UserWarning, stacklevel=2)
    cores = _sens_check_common(fn, sim_args, cores, check_metrics=False)
    sim_args = _e2_sim_args(sim_args, fn)
    sim_args = {} if sim_args is None else dict(sim_args)
    own = [k for k in sim_args if k in ("start_value", "dca", "dca_mode", "dca_value", "dca_span", "dca_unit", "dca_skip")
           or str(k).startswith("dca.")]
    if own:
        chk_stop("rs.sim_args_eigen", fn, ", ".join(own))
    sim_args = _args_set({}, sim_args, "planning_lumpsum_vs_dca")
    data = data.copy()
    chk_col_nofactor(data, "date", "planning_lumpsum_vs_dca")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    data["date"] = _to_date(data["date"], "planning_lumpsum_vs_dca: data$date")
    data = data.iloc[np.argsort(_days(data["date"].to_numpy()), kind="stable")].reset_index(drop=True)
    _memo_seed_dates(data["date"])     # Prüf-Cache: die Fenster sind Ausschnitte dieser Datumsspalte (seit 1.5.1)
    d = data["date"].to_numpy().astype("datetime64[D]")
    dn = _days(d)
    if sim_args.get("tax") is not None:
        _sw.warn(chk_msg("b2b.m_planning_lumpsum_vs_dca"), UserWarning, stacklevel=2)
    cmod = importlib.import_module("simlev.config")
    wraps = cmod._strategy_wrappers(strategy)   # Fonds-Wrapper: Asset-Name ist keine Kursspalte (_strategy_columns)
    # seit 1.6.7: jeder Monatserste des Kalenders ist ein Starttermin; der Lauf beginnt am ersten Handelstag ab diesem
    # Tag im selben Monat (Zeile mit mindestens einem Kurs der Strategie). Bis 1.6.6 nur Monatserste, die eine
    # Datenzeile sind (auf Handelstagsdaten nie im Januar oder Mai; mit Zeilen ohne Kurs am Ersten ein Abbruch)
    # seit 1.6.5: ein Start zählt, wenn sein Fenster am letzten Datentag endet (ab max(d) + 1 gerechnet)
    last_ok = _seq_date_2nd(d.max() + np.timedelta64(1, "D"), "-" + _r_num_str(horizon) + " years")
    kcols = [c for c in cmod._strategy_columns(strategy) if c in data.columns]
    o = _of_rv(13, np.concatenate([dn.astype(np.float64)] + [data[c].to_numpy(dtype=np.float64) for c in kcols]),
               [float(d.size), float(len(kcols)), float(_days(np.atleast_1d(last_ok))[0])], 2 * d.size + 1)
    m = int(o[0])
    starts = o[1:1 + m].astype(np.int64).astype("datetime64[D]")
    s0 = o[1 + d.size:1 + d.size + m].astype(np.int64).astype("datetime64[D]")
    if not len(starts):   # seit 1.6.4 vor seq (vorher "wrong sign in 'by' argument")
        chk_stop("rs.horizont_kurz", fn)
    sel = _seq_by(1, len(starts), step)
    starts, s0 = starts[sel.astype(np.int64) - 1], s0[sel.astype(np.int64) - 1]
    # seit 1.6.7: mit liquidate = True exakt, wenn die Liquidation nichts kostet (ohne Steuer, Ordergebühr und
    # Spread): der Tag der Liquidation zählt dann nicht zur Prüfung der Stückzahlen (bis 1.6.6 stets die Näherung)
    costs = sim_args.get("costs")
    liq_frei = (sim_args.get("liquidate") is True and sim_args.get("tax") is None
                and (costs is None or costs.get("order_fee") is None)
                and all(a.get("spread") is None or a.get("spread") == 0 for a in strategy.values()))
    # seit 1.6.7: das DCA-Depot liquidiert nie schon am Ende der Einstiegsphase (es wird bis zum Horizont
    # fortgeschrieben; in der Näherung enthält der Index der Einmalanlage deren Liquidation am Horizont, die Kosten
    # zählten sonst doppelt)
    dargs = dict(sim_args, liquidate=False) if sim_args.get("liquidate") is True else sim_args
    simulation = _simulation()
    result_index = _ext("withdrawal", "result_index")
    wmod = importlib.import_module("simlev.wrapper")
    to_frame = _ext("_sim_base", "_to_frame")
    hz = _r_num_str(horizon) + " years"
    mo = _r_num_str(months) + " months"
    cache = {}

    def px(a, dates, navs=None):
        if a in wraps:
            nd, nv = navs[a]
            i = np.searchsorted(nd, _days(np.atleast_1d(dates)), side="right")
            i[i == 0] = 1
            return nv[i - 1]
        if a not in cache:
            cache[a] = _fill_locf(data[a].to_numpy(dtype=np.float64))
        k = np.searchsorted(dn, _days(np.atleast_1d(dates)), side="right")
        return cache[a][k - 1]

    rate_m = float(_of_rv(10, [float(amount), float(months)], [0.0], 1)[0])   # amount / months im Kern (op 61 Art 10)

    def run(ss):
        s, s1 = ss
        e = _seq_date_2nd(s, hz) - np.timedelta64(1, "D")
        e_dca = _seq_date_2nd(s, mo) - np.timedelta64(1, "D")
        w = data[(d >= s1) & (d <= e)].reset_index(drop=True)
        ls = simulation(w, strategy, start_value=amount, **sim_args)
        wd = data[(d >= s1) & (d <= e_dca)].reset_index(drop=True)
        from ._sim_blocks import dca_plan
        dp = dca_plan(value=rate_m, span=1, unit="month", skip=True)
        # seit 1.6.7: kostet die Liquidation nichts, liquidiert das DCA-Depot nicht schon am Ende der Einstiegsphase
        dca = simulation(wd, strategy, start_value=rate_m, dca=dp, **dargs)
        if cash_rate != 0:
            # seit 1.6.7: Zinsen des noch nicht gezahlten Betrags (Kern op 61 Art 12), mit der letzten Rate angelegt
            dts = np.asarray(dca["dates"]).astype("datetime64[D]")
            dp["extra"] = float(_of_rv(12, np.concatenate([[float(amount), rate_m],
                                                           np.asarray(dca["invested"], dtype=np.float64),
                                                           _days(dts).astype(np.float64)]),
                                       [float(dts.size), float(cash_rate), float(months)], 1)[0])
            dca = simulation(wd, strategy, start_value=rate_m, dca=dp, **dargs)
        ix = result_index(ls)
        # Fonds-Wrapper: Kurs = Anteilswert im Fenster der Einmalanlage (wie in simulation() aus den inneren Spalten)
        navs = {}
        if wraps:
            wf = to_frame(w.copy())
            wf.filled_attr = None
            for a in wraps:
                nv = wmod._wrapper_nav_calc(wf, strategy[a]["wrapper"], sim_args.get("splits"), tag="Wrapper '%s'" % a,
                                            who="planning_lumpsum_vs_dca: Wrapper '%s'" % a)
                navs[a] = wmod._nav_raw(nv)
        ixd = np.asarray(ix["date"]).astype("datetime64[D]")
        ixv = ix["value"].to_numpy(dtype=np.float64)
        wmax = np.asarray(wd["date"]).astype("datetime64[D]").max()
        k = int(np.nonzero(ixd == wmax)[0][0])
        assets = list(dca["report"].keys())
        rows = np.arange(k, len(ix) - 1 if (liq_frei and len(ix) - 1 > k) else len(ix))
        dw = np.asarray(dca["worth"], dtype=np.float64)
        nd = dw.size
        ddates = np.asarray(dca["dates"])
        # seit 1.6.7 im Kern (research_vec op 61 Art 9): Stückzahlen der Einmalanlage ab Zeile k konstant, dann hält
        # das DCA-Depot seine Stückzahlen (Summe über die Anlagen), sonst letzter DCA-Wert mal Indexentwicklung
        xs = [np.concatenate([np.asarray(_report_get(ls["report"], a, "worth"), dtype=np.float64)[rows],
                              np.asarray(px(a, ixd[rows], navs), dtype=np.float64)]) for a in assets]
        xs += [np.array([_report_get(dca["report"], a, "worth")[nd - 1], px(a, ddates[nd - 1:nd], navs)[0],
                         px(a, ixd[-1:], navs)[0], _report_get(dca["report"], a, "money")[nd - 1]], dtype=np.float64)
               for a in assets]
        xs.append(np.array([dw[-1], ixv[-1], ixv[k]], dtype=np.float64))
        # seit 1.6.7: Liquidation mit Kosten (nicht frei) stets über die Näherung (die Stückzahlen der Einmalanlage
        # zeigen die Kosten am Horizont nicht; der Sparplan-Lauf liquidiert nicht)
        o = _of_rv(9, np.concatenate(xs), [float(len(assets)), float(rows.size),
                                           1.0 if (sim_args.get("liquidate") is True and not liq_frei) else 0.0], 2)
        return (float(np.asarray(ls["worth"], dtype=np.float64)[-1]), float(o[1]), bool(o[0] == 1))
    # seit 1.6.7: Hinweise und Warnungen der Läufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
    res = list(_par_lapply(list(zip(starts, s0)), lambda s: _lauf_sammeln(run, s), cores))
    ww = _laeufe_ausgeben(res)
    res = [o["v"] for o in res]
    lump = np.array([r[0] for r in res], dtype=np.float64)
    dcav = np.array([r[1] for r in res], dtype=np.float64)
    exact = np.array([r[2] for r in res], dtype=bool)
    adv = _of_rv(10, np.concatenate([lump, dcav]), [1.0], lump.size)   # lump / dcav - 1 im Kern (op 61 Art 10)
    tab = SimLevLumpSum({"start": starts, "lump_sum": lump, "dca": dcav, "advantage": adv, "exact": exact})
    # seit 1.6.5: Fast-Gleichstand |advantage| <= 1e-12 (Regel _near_eq) weder vorn noch
    # hinten
    tab.attrs["summary"] = _ls_summary(adv)
    tab.attrs["settings"] = {"amount": amount, "months": months, "horizon": horizon}
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# ─────────────────────────────────────────────────────────────────────────────
# Hebel
# ─────────────────────────────────────────────────────────────────────────────

def series_leverage(data, index, *, leverage=2, rate=0, expense=0, spread=0, start=100):
    """Gehebelte Reihe aus einem Index erzeugen (täglich zurückgesetzt, MSCI-Formel plus Kosten).

    Bildet eine täglich zurückgesetzte Hebelreihe (Niveau) nach der MSCI-Formel plus Fondskosten (wie die
    Ticker-Parameter L, E, SP und FR bei testfol.io): r = L x + (1 - L) i T/360 - TER· T/365 - s· m(L) T/360 mit
    Indexrendite x, Kalendertagen T seit der Vorzeile, m(L) = max(L-1, 0) + max(-L, 0) und i, TER, s als Anteil
    (Prozentangabe / 100); der Zins gilt für den Tag der Rendite. Das Ergebnis kann als Kursspalte in
    ``simulation()`` dienen; für die Anpassung an ein echtes Produkt siehe ``backcast_fit()``.

    Args:
        data: DataFrame mit Spalte ``date`` und der Indexspalte.
            Seit 1.6.4 mindestens eine Datenzeile (vorher ergab R bei 0 Zeilen still 100).
            Seit 1.6.5 muss ``date`` aufsteigend und ohne NA sein.
        index: Spaltenname des Index (Niveau, nicht Rendite; Lücken werden mit dem letzten Wert gefüllt).
            Seit 1.7.0 rechnet die Reihe nur an den Handelstagen des Index (Attribut filled der Spalte bzw. Regel auto
            der Indikatoren): an Tagen ohne Handel steht der Vorwert, Zins und Kosten laufen über die Kalendertage seit
            dem letzten Handelstag. ``sensitivity_leverage()`` übergibt diese Handelstage als filled an
            ``simulation()``; ein Knock-out ändert den Kalender nicht.
            Seit 1.6.4 geprüft: Zahlenspalte in data (kein Faktor). Seit 1.6.5 nach dem Auffüllen endlich und > 0
            (sonst Fehler mit Zeile).
        leverage: Hebel L als Zahl (Standard 2; negativ für Short).
        rate: Finanzierungszins in Prozent p. a. (Standard 0): Skalar, Spaltenname, Vektor der Länge
            ``nrow(data)``, ``data.frame(date, value)`` oder benannter Vektor mit Datumsnamen.
            Seit 1.6.5 ohne fehlende Werte (Lücke ist ein Fehler).
            Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis):
            davor ist die Reihe NA, der Startwert steht in der ersten Zeile mit Zins; bis 1.6.6 galt davor der
            erste Wert.
        expense: TER in Prozent p. a. (Standard 0).
        spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
        start: Startwert der Reihe in der ersten Zeile (Standard 100).
            Seit 1.6.4 eine Zahl > 0.

    Returns:
        Numerischer Vektor (Niveau, Länge ``nrow(data)``); fällt eine Tagesrendite auf -100 Prozent oder darunter,
        bleibt die Reihe ab dort bei 0.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["idx"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["zins"] = 2.0
        d["l2"] = simlev.series_leverage(d, "idx", leverage=2, rate="zins", expense=0.6, spread=0.3)
        print(d.tail(2))
    """
    # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from .data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, "series_leverage")
    if _o is not None:
        return _sl_zurueck(series_leverage(data, index, leverage=leverage, rate=rate, expense=expense, spread=spread, start=start), _o)
    index = _lev_check("series_leverage", data, index, rate, expense, spread)   # seit 1.6.4
    if len(data) == 0:   # seit 1.6.4 (bis 1.6.3 Fehler je Sprache verschieden, R 100)
        chk_stop("zeilen_keine", "series_leverage", "data")
    leverage = chk_num1(leverage, "series_leverage", "leverage")
    start = chk_num1(start, "series_leverage", "start", lo=0, lo_open=True)
    rate, expense, spread = _lev_scalar(rate), chk_scalar(expense), chk_scalar(spread)
    return _lev_reihe(data, index, leverage, rate, expense, spread, start, _lev_handel("series_leverage", data, index))


def _lev_handel(fn, data, index):
    """Handelstage des Index (seit 1.6.7): Attribut filled der Spalte bzw. Regel auto der Indikatoren (Hinweise wie
    dort); R ``.lev_handel``."""
    from .indicators import _spalte_maske
    dts = np.ascontiguousarray(_days(_to_date(data["date"], "data$date")), dtype=np.float64)
    mask, _, _ = _spalte_maske(fn, index, np.asarray(data[index], dtype=np.float64), data, dts, "auto")
    return np.asarray(mask) != 0


def _lev_reihe(data, index, leverage, rate, expense, spread, start, hd):
    """Hebelreihe im Kern (sl_idx_leverage, core/slc_idx.cpp): Lücken des Index per LOCF, Tagesrendite, Knock-out; seit
    1.6.7 nur an den Handelstagen hd des Index (dazwischen der Vorwert, Kosten über die Kalendertage seit dem letzten);
    R ``.lev_reihe``."""
    dts = np.ascontiguousarray(_days(_to_date(data["date"], "data$date")), dtype=np.float64)
    # seit 1.6.7 ohne Rückwärtsfüllen: Reihe erst ab der ersten Zeile mit Zins (davor NA, Startwert dort)
    rt = np.ascontiguousarray(np.broadcast_to(np.asarray(_ext("backcast", "_resolve_series")(rate, data, "rate", vorher=False),
                                                         dtype=np.float64), (len(dts),)))
    from . import _ext as _kern
    v = np.full(len(dts), np.nan)
    ok = np.flatnonzero(~np.isnan(rt))
    if not ok.size:
        return v
    z = slice(int(ok[0]), len(dts))
    w = np.empty(len(dts) - int(ok[0]))
    _kern.slc_idx_leverage(np.ascontiguousarray(np.asarray(data[index], dtype=np.float64)[z]), np.ascontiguousarray(dts[z]),
                           np.ascontiguousarray(rt[z]), np.ascontiguousarray(np.asarray(hd)[z], dtype=np.int32),
                           float(leverage), float(expense), float(spread), float(start), w)
    v[z] = w
    return v


@_study_scope
def sensitivity_leverage(data, index, *, leverages=None, rate=0, expense=0, spread=0, strategy=None, sim_args=None,
                         metrics=None, cores="auto"):
    """Kennzahlen über den Hebel.

    Erzeugt für jeden Hebel eine Reihe mit ``series_leverage()``, simuliert sie als Buy-and-Hold (oder mit einer
    eigenen Strategie für das Asset ``"LEV"``) und bestimmt den Hebel mit der höchsten CAGR bzw. Sharpe Ratio, wie
    die LETF-Analyse von testfol.io. An ``simulation()`` wird ein DataFrame mit den Spalten ``date`` und ``LEV``
    übergeben, seit 1.6.5 dazu alle übrigen Spalten von ``data`` (Signal- und Ereignisspalten einer eigenen
    Strategie).

    Args:
        data: DataFrame mit Spalte ``date`` und der Indexspalte.
            Seit 1.6.5 geprüft wie in ``series_leverage``; eine Spalte ``LEV`` ist ein Fehler.
        index: Spaltenname des Index (Niveau, nicht Rendite; Lücken werden mit dem letzten Wert gefüllt).
        leverages: Numerischer Vektor der zu prüfenden Hebel (Standard ``seq(0.5, 4, by = 0.25)``).
            Seit 1.6.4 endliche Zahlen.
        rate: Finanzierungszins in Prozent p. a. (Standard 0): Skalar, Spaltenname, Vektor der Länge
            ``nrow(data)``, ``data.frame(date, value)`` oder benannter Vektor mit Datumsnamen.
            Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis);
            die Läufe beginnen in der ersten Zeile mit Zins.
        expense: TER in Prozent p. a. (Standard 0).
        spread: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
        strategy: Optional Strategie mit dem Asset ``"LEV"``; ``None`` (Standard) = Buy-and-Hold-ETF mit 30
            Prozent Teilfreistellung (``asset_config("etf", "bnh", partial_exemption = 30)``).
            Seit 1.6.5 muss eine eigene Strategie das Asset ``"LEV"`` enthalten (sonst Fehler).
        sim_args: Benannte Liste gemeinsamer Argumente für alle Läufe (Standard ``{}``): Argumente von
            ``simulation()`` außer ``data`` und ``strategy``, also auch Bausteine (z. B. ``dca = dca_plan(100,
            1)``, ``tax = tax_profile()``) und Pfade zu Parametern der Bausteine (``"dca.value"``, siehe
            ``sensitivity_grid``). Alte Einzelargumente (bis 0.8.0, vor den Bausteinen, z. B. ``dca_value``)
            ergeben einen Fehler, der den Baustein nennt.
        metrics: Funktion ``SimLevResult -> benannter numerischer Vektor`` (Standard
            ``bootstrap_study_metrics()``).
            Seit 1.6.4 müssen die Namen der Kennzahlen eindeutig und nicht leer sein und dürfen keiner festen Spalte
            des Ergebnisses gleichen (sonst Fehler nach dem Rechnen).
        cores: Anzahl Prozesse (Fork auf Unix):
            ``"auto"`` (Standard seit 1.6.4; bis 1.6.3 1) oder eine ganze Zahl ≥ 1.
            Mit ``"auto"`` rechnet SimLev die ersten Einheiten nacheinander, misst ihre Rechenzeit und wählt dann
            die Zahl der Prozesse und der Kern-Threads je Lauf selbst (Planer, gleiche Regel in R, Python
            und Julia): höchstens Zahl der freien Prozessoren (Prozessoren minus andere laufende Prozesse gleicher oder höherer Priorität), so viele,
            wie der freie Speicher trägt, und nur, wenn die
            Startkosten kleiner sind als der Gewinn (kleine Rechnungen bleiben bei einem Prozess; ohne ``fork``
            (Windows, macOS) immer einer).
            Ausgaben, Meldungen, Warnungen und Fehler der Einheiten erscheinen dabei wie mit ``cores = 1``, in
            Einheitenreihenfolge.
            Eine feste Zahl ist seit 1.6.5 der Höchstwert der automatischen Wahl: SimLev misst und plant wie mit
            ``"auto"``, nimmt aber höchstens so viele Prozesse (bis 1.6.4 immer so viele ohne Messung; ohne ``fork``
            nacheinander); höchstens Zahl der nutzbaren Prozessoren (unter Linux die dem Prozess erlaubten): mehr wird mit einem Hinweis begrenzt.
            In Julia erscheinen Ausgaben, die
            eigene Funktionen (etwa ``metrics``) direkt mit ``println`` schreiben, bei mehreren Aufgaben in der
            Reihenfolge, in der die Einheiten fertig werden (in R und Python in Einheitenreihenfolge). Das Ergebnis
            hängt nicht von cores ab.
            Je paralleler Einheit rechnen die Kerne mit höchstens Zahl der Prozessoren / Läufe Threads (mindestens 1).

    Returns:
        DataFrame der Klasse ``SimLevSensitivity`` mit ``leverage`` und den Kennzahlen aus ``metrics``
        (fehlgeschlagene Läufe fehlen; seit 1.6.5 mit Warnung und Attribut ``failed``, DataFrame mit ``leverage``
        und ``error``; schlagen alle fehl, ein Fehler); Attribut ``optimal`` (benannter Vektor ``cagr``, ``sharpe``:
        Hebel mit maximaler CAGR bzw. Sharpe Ratio; seit 1.6.4 NA ohne diese Kennzahl bzw. ohne Wert; seit 1.6.5 NA
        mit Hinweis, wenn mehrere Hebel mit dem besten Wert gleichauf liegen, Abstand höchstens relativ 1e-12, z. B.
        die Sharpe Ratio ohne Finanzierungskosten und ohne risikolosen Zins) und ``kind = "leverage"``. Mit Sparplan (``sim_args``) ist ``cagr``
        geldgewichtet (XIRR). Ausgabe und Grafik über ``print()`` und ``plot()``.

        Seit 1.7.0: Fällt eine Tagesrendite der Hebelreihe auf -100 % oder darunter (Knock-out), bleibt die Reihe
        danach bei 0. Die Spalte ``knockout`` ist dann wahr, ``cagr`` ist -1 (statt einer Rechnung mit dem Rest 1e-8),
        es erscheint eine Warnung, und der Hebel kann nicht optimal sein. Der Sharpe-optimale Hebel liegt bei täglich
        zurückgesetztem Hebel rechnerisch am Rand des Rasters: Mittel und Schwankung der Tagesrendite wachsen etwa
        linear mit dem Hebel L, die Sharpe Ratio ist näherungsweise a + b / L mit b proportional zu Zins minus TER
        minus risikolosem Zins und damit monoton in L (b > 0: kleinster Hebel, etwa mit ``rate = 3`` und ohne
        risikolosen Zins; b < 0: größter Hebel, etwa mit ``expense = 0.5``; b = 0: alle gleichauf, ``NA``). Liegt er
        am Rand, erscheint ein Hinweis.

        Warnungen und Hinweise der einzelnen Läufe (z. B. von ``simulation()``) erscheinen seit 1.7.0 nach der
        Studie je Text einmal, bei mehreren Läufen mit der Anzahl (z. B. „(3-mal)“; Warnungen als
        :class:`SimLevWarning`); die Warnungen stehen zusätzlich im Attribut ``warnings`` (``.attrs``)
        (DataFrame mit ``warning`` und ``count``; fehlt ohne Warnung).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1500
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["idx"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        lv = simlev.sensitivity_leverage(d, "idx", leverages=[1, 1.5, 2, 3], rate=2, expense=0.5)
        print(lv)
    """
    fn = "sensitivity_leverage"
    # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    from .data_prep import _sl_sort_date
    data = _sl_sort_date(data, fn)
    index = _lev_check(fn, data, index, rate, expense, spread)   # seit 1.6.4
    if leverages is not None:
        lv = _vec(leverages)
        if not (lv and all(isinstance(z, (int, float)) and not isinstance(z, bool) and np.isfinite(z) for z in lv)):
            chk_stop("e2.zahlen_endlich", fn, "leverages")
    if strategy is not None:
        _sens_check_sim(data, strategy)
        # seit 1.6.5: die Strategie muss das Asset LEV enthalten
        if "LEV" not in [str(k) for k in strategy.keys()]:
            chk_stop("b2b.lev_asset", fn)
    # seit 1.6.5: alle Spalten von data gehen mit an simulation(); Spalte LEV = Fehler
    if "LEV" in [str(c) for c in data.columns]:
        chk_stop("b2b.lev_spalte", fn)
    cores = _sens_check_common(fn, sim_args, cores, metrics)
    sim_args = _e2_sim_args(sim_args, fn)
    rate, expense, spread = _lev_scalar(rate), chk_scalar(expense), chk_scalar(spread)
    leverages = _seq_by(0.5, 4, 0.25) if leverages is None else np.atleast_1d(np.asarray(leverages, dtype=np.float64))
    sim_args = _args_set({}, sim_args, "sensitivity_leverage")
    metrics = _metrics_default(metrics)
    if strategy is None:
        from .config import asset_config, create_strategy
        strategy = create_strategy(LEV=asset_config(asset_class="etf", trading="bnh", partial_exemption=30))
    simulation = _simulation()
    dts = _to_date(data["date"], "data$date")
    extra = [c for c in data.columns if str(c) != "date"]

    # seit 1.6.7: die Hebelreihe trägt die Handelstage des Index (Attribut filled an simulation(); ein Knock-out
    # ändert den Kalender nicht), Einträge von filled für die übrigen Spalten bleiben
    hd = _lev_handel(fn, data, index) if len(data) else np.zeros(0, dtype=bool)
    fl = pd.DataFrame({"LEV": ~hd})
    fm = data.attrs.get("filled") if isinstance(data, pd.DataFrame) else None
    if isinstance(fm, pd.DataFrame) and len(fm) == len(data):
        for c in extra:
            if c in [str(x) for x in fm.columns]:
                fl[c] = np.asarray(fm[c], dtype=bool)

    # seit 1.6.7: Läufe ab der ersten Zeile mit Zins (davor hat die Hebelreihe keinen Wert)
    z0 = _lev_k0(data, rate) if len(data) else 0
    fl = fl.iloc[z0:].reset_index(drop=True)

    def run(L):
        lev = _lev_reihe(data, index, L, rate, expense, spread, 100, hd)[z0:]
        # seit 1.6.7 im Kern (op 61 Art 8): Werte <= 0 als 1e-8, dazu 1 = Knock-out (ein Wert <= 0)
        lo = _of_rv(8, lev, [], len(lev) + 2)
        ko = bool(lo[-1] == 1)
        lev = lo[:-2]
        df = pd.DataFrame({"date": dts[z0:], "LEV": lev})
        for c in extra:
            df[c] = data[c].to_numpy()[z0:]
        df.attrs["filled"] = fl
        try:
            res = simulation(df, strategy, **sim_args)
        except Exception as e:  # noqa: BLE001
            return _cond_msg(e)
        # seit 1.6.7: Knock-out als zweites Element (unten Spalte knockout, cagr -1 statt der Rechnung mit dem Rest 1e-8)
        return (_as_series(metrics(res)), ko)
    out = list(_par_lapply(list(leverages), lambda L: _lauf_sammeln(run, L), cores))   # seit 1.6.7 gesammelt
    ww = _laeufe_ausgeben(out)
    out = [o["v"] for o in out]
    ok = np.array([not isinstance(o, str) for o in out], dtype=bool)
    # seit 1.6.5: alle fehlgeschlagen = Fehler, einzelne = Warnung und Attribut failed (bis 1.6.4 still)
    _sens_failed(fn, [o for o in out if isinstance(o, str)], len(out))
    kov = np.array([bool(o[1]) for o in out if not isinstance(o, str)], dtype=bool)
    good = [o[0] for o in out if not isinstance(o, str)]
    # seit 1.6.4: Namen der Kennzahlen eindeutig, nicht leer und nicht leverage
    for m in good:
        chk_kennzahlen(list(m.index), len(m), ["leverage"], fn)
    cols = {"leverage": leverages[ok]}
    if good:
        mnames = [str(k) for k in good[0].index]
        M = np.array([g.to_numpy(dtype=np.float64) for g in good], dtype=np.float64)
        for j, k in enumerate(mnames):
            cols[k] = M[:, j]
    if "cagr" in cols:
        cols["cagr"] = np.where(kov, -1.0, cols["cagr"])
    cols["knockout"] = kov
    tab = SimLevSensitivity(cols)
    tab.attrs["kind"] = "leverage"
    lv = tab["leverage"].to_numpy(dtype=np.float64)
    kom = tab["knockout"].to_numpy(dtype=bool) if "knockout" in tab.columns else np.zeros(len(tab), dtype=bool)
    # seit 1.6.7: Hebel mit Knock-out mit Warnung, von der Wahl des optimalen Hebels ausgenommen
    if kom.any():
        _sw.warn(chk_msg("k.lev_knockout", fn, ", ".join(_fmt.format(lv[kom]))))
    # seit 1.6.4 immer cagr und sharpe, NA ohne Spalte bzw. ohne Wert (bis dahin fehlte cagr ohne Spalte
    # oder bei lauter NA, der Druck las dann den Sharpe-Hebel als CAGR); seit 1.6.5 NA mit
    # Hinweis, wenn mehrere Hebel mit dem besten Wert gleichauf liegen (_near_eq)

    def best(k):
        if k not in tab.columns:
            return _NA
        v = tab[k].to_numpy(dtype=np.float64).copy()
        v[kom] = _NA
        b = _lev_best(v)
        if b[0] == 0:
            return _NA
        if b[1] == 1:
            from ._util import _message
            _message(chk_msg("b2b.lev_gleichauf", fn, k))
            return _NA
        idx = int(b[0])
        return lv[idx - 1]
    opt = {"cagr": best("cagr"), "sharpe": best("sharpe")}
    tab.attrs["optimal"] = pd.Series(opt, dtype=np.float64)
    # seit 1.6.7: Hinweis, wenn der Sharpe-optimale Hebel am Rand des Rasters liegt (bei täglich zurückgesetztem
    # Hebel rechnerisch der Regelfall, siehe Hilfe)
    so = float(opt["sharpe"])
    if not math.isnan(so) and len(set(lv.tolist())) > 1 and (so == lv.min() or so == lv.max()):
        from ._util import _message
        _message(chk_msg("k.lev_rand", fn, _fmt.format(so)[0]))
    if not ok.all():
        tab.attrs["failed"] = pd.DataFrame({"leverage": leverages[~ok],
                                            "error": np.array([o for o in out if isinstance(o, str)], dtype=object)})
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# Spalten einer Sensitivitätstabelle (seit 1.6.7): Varianten bzw. Hebel und Knock-out; Kennzahlen von
# bootstrap_study_metrics(); alle übrigen sind eigene Kennzahlen aus metrics
_SENS_STRUKTUR = ("frequency", "offset", "band", "band_type", "leverage", "knockout")
_SENS_STANDARD = ("cagr", "ttwror", "final_value", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "ulcer_index",
                  "longest_drawdown", "sharpe", "sortino", "calmar", "omega", "mean", "sd", "skewness", "kurtosis",
                  "lpm", "hpm", "taxes", "trades")


def _sens_metric_check(x, metric, fn):
    """``metric`` muss eine Kennzahl-Spalte sein (seit 1.6.7; Paketmeldung mit den möglichen Namen)."""
    mc = [c for c in x.columns if c not in _SENS_STRUKTUR and x[c].dtype.kind in "biuf"]
    if not isinstance(metric, str) or metric not in mc:
        chk_stop("b9.sens_metric", fn, str(metric), ", ".join(mc))
    return metric


def _sens_best_line(v, metric):
    """Linie beim besten Wert (seit 1.6.7): Richtung aus dem Kern (Regel 1); (Zeile 1-basiert, 0 Maximum /
    1 Minimum), Zeile 0 ohne Linie (Kennzahl ohne Richtung oder ohne Wert)."""
    r = int(_cext.slc_bst_richtung(metric, 1))
    vv = np.ascontiguousarray(np.asarray(v, dtype=np.float64))
    o = np.empty(1)
    _cext.research_vec(55, vv, np.array([14.0, float(vv.size), float(r)]), o)   # im Kern (op 55 Art 14)
    return (int(o[0]), 0 if o[0] == 0 else r)


def _lev_opt1(x, k):
    """Optimaler Hebel einer Kennzahl aus den vorhandenen Zeilen (seit 1.6.7 auch im Druck): Knock-out zählt nicht,
    Gleichstand (``_lev_best``) ergibt NA."""
    if k not in x.columns:
        return _NA
    v = x[k].to_numpy(dtype=np.float64).copy()
    if "knockout" in x.columns:
        v[x["knockout"].to_numpy(dtype=bool)] = _NA
    b = _lev_best(v)
    if b[0] == 0 or b[1] == 1:
        return _NA
    idx = int(b[0])
    return float(x["leverage"].to_numpy(dtype=np.float64)[idx - 1])


def _lev_best(v):
    """Bester Hebel (seit 1.6.7 im Kern, ``research_vec`` op 61 Art 7): which.max (1-basiert, 0 = kein Wert) und 1 =
    mehrere Werte gleichauf mit dem besten (Regel ``_near_eq``; NA zählt nicht)."""
    return _of_rv(7, np.asarray(v, dtype=np.float64), [1e-12], 2)


# plot.SimLevSensitivity (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_sens, "SimLevSensitivity")``
from .svg import _plot_method  # noqa: E402

SimLevSensitivity.plot = _plot_method(_plot_sens, "SimLevSensitivity")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), list(__all__))

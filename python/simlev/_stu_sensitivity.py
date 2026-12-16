"""Parameterstudien um ``simulation()`` (R: ``stu_sensitivity.R``).

- :func:`sensitivity_grid`         beliebige ``simulation()``-Argumente im Raster
- :func:`sensitivity_rebalancing`  Rebalancing-Frequenz, Versatz und Bänder
- :func:`sensitivity_leverage`     Kennzahlen über den Hebel, optimaler Hebel

Diese Datei enthält: _numna(), _args_set(), _sens_check_sim(), _e2_check_strategy(), _e2_sim_args(),
  _sens_check_common(), _lev_k0(), _sens_failed(), _metrics_default(), _as_series(), _table_msg(), _paste_vec(),
  _is_list_value(), _grid_frame(), _cell(), _GRID_ERZEUGER, _GRID_PFLICHT, _grid_baustein(), _grid_wert(),
  _grid_kurztext(), _all_equal_num(), _RFrame(), SimLevSensitivity(), _plot_sens(),
  _num1(), _FREQ, _vec(), _SENS_STRUKTUR, _SENS_STANDARD, _sens_metric_check(), _lev_opt1(), _lev_best().
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._sim_base import _study_scope  # Prüf-Cache je Studie (seit 1.5.1)
from ._r import fmt as _fmt
from ._r.parallel import par_lapply as _par_lapply
from ._stu_util import _laeufe_ausgeben, _lauf_sammeln
from ._ueb_param_search import _expand_grid, _py
from ._sim_param_search import _isna
from ._ipr_pruefen import _match_arg
from ._pla_param_search import _seq_by
from ._sim_util import _cond_msg
from ._iau_svg import (_res_fig, _res_finish, _res_line, _res_panel, _res_points, _res_range, _res_rect, _res_text,
                  _res_tx, _res_vline)
from ._gnu_util import _ext
from . import _ext as _cext
from ._ipr_pruefen import _e5_choice  # seit 1.6.4
from ._ueb_util import _fmt_vec
from ._r.rlist import _PrintFormat
from ._ipr_pruefen import chk_bool1, chk_cores, chk_col_nofactor, chk_msg, chk_range_text, chk_scalar, chk_stop
from ._ipr_pruefen import chk_fmt, chk_kennzahlen  # seit 1.6.4

__all__ = ["sensitivity_grid", "sensitivity_rebalancing", "sensitivity_leverage", "SimLevSensitivity"]

from ._gnu_sensitivity import _NAN


def _numna(e):
    """Zahl oder NA (``None``/``pd.NA`` → NA); ein NaN behält sein Bitmuster (NA bleibt NA, NaN bleibt NaN)."""
    return _NA if (e is None or e is pd.NA or e is pd.NaT) else float(e)


def _args_set(args, over, who):
    from ._ueb_sim_blocks import _sim_args_set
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


def _lev_k0(data, rate):
    """Erste Zeile mit Zins, 0-basiert (seit 1.7.0; davor rechnet die Hebelreihe nicht; R ``.lev_k0``)."""
    rt = np.broadcast_to(np.asarray(_ext("_idx_backcast", "_resolve_series")(rate, data, "rate", vorher=False),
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
    return _ext("_stu_bootstrap", "bootstrap_study_metrics") if metrics is None else metrics


def _as_series(m):
    if isinstance(m, pd.Series):
        return m
    if isinstance(m, Mapping):
        return pd.Series(dict(m), dtype=np.float64)
    return pd.Series(np.asarray(m, dtype=np.float64))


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
    """``paste(v, collapse = "/")``; ein fehlendes Element (None, NaN) als ``NA`` wie in R."""
    if v is None:
        return "NA"
    return "/".join("NA" if s is None else str(s) for s in np.atleast_1d(_fmt.as_character(np.atleast_1d(np.asarray(v)))))


def _is_list_value(v):
    return isinstance(v, (list, tuple, np.ndarray, pd.Series)) and not isinstance(v, str)


def _grid_frame(grid):
    """``expand.grid(grid)`` bzw. data.frame unverändert; Listen-Spalten als object."""
    if isinstance(grid, pd.DataFrame):
        return grid.reset_index(drop=True)
    cols = {}
    for k, v in dict(grid).items():
        vals = list(v) if _is_list_value(v) else [v]
        # Listen-Spalte; seit 1.7.1 auch eine Liste ganzer Bausteine (dict-artig, z. B. tax_profile()) wie die
        # Tabelle mit Objektspalte (bis 1.7.0 Abbruch mit TypeError); seit 1.7.1 auch ein einzelner Baustein ohne
        # Liste wie die Liste mit einem Element (bis 1.7.0 TypeError)
        if (any(_is_list_value(e) for e in vals) or (_is_list_value(v) and any(isinstance(e, Mapping) for e in vals))
                or _grid_baustein(v) is not None):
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


# Bausteinspalte von sensitivity_grid() als Kurztext (seit 1.7.1; bis 1.7.0 blieb das Objekt in der Spalte): Name des
# Erzeugers und in Klammern die Felder, deren Text von dem des Standardbausteins abweicht (Erzeuger ohne Argumente;
# mit Pflichtargumenten der Erzeuger mit den Pflichtfeldern des Bausteins, die dann immer erscheinen), als
# feld=wert, mit ", " getrennt, in der Reihenfolge der Felder. Gleiche Regel in R und Julia.
_GRID_ERZEUGER = {"SimLevSimCosts": "sim_costs", "SimLevDcaPlan": "dca_plan", "SimLevRebalancePlan": "rebalance_plan",
                  "SimLevSplitRule": "split_rule", "SimLevTaxProfile": "tax_profile", "SimLevIncomeRate": "income_rate",
                  "SimLevIncomeTariff": "income_tariff", "SimLevHarvestRule": "harvest_rule"}
_GRID_PFLICHT = {"dca_plan": ("value", "span"), "split_rule": ("thresh",), "income_rate": ("marginal_rate",),
                 "income_tariff": ("taxable_income",)}


def _grid_baustein(x):
    """Erzeuger eines Bausteins (``None``, wenn ``x`` kein Baustein ist; R: ``.grid_baustein``)."""
    cl = getattr(x, "r_class", None) if isinstance(x, Mapping) else None
    return _GRID_ERZEUGER.get(cl[0]) if cl else None


def _grid_wert(v):
    """Text eines Feldwerts (R: ``.grid_wert``): Zahlen wie ``as.character()``, Texte in doppelten Anführungszeichen
    (mit \\" und \\\\), TRUE/FALSE, NA, NULL, Datum als Text "JJJJ-MM-TT", Vektoren und Listen als c(a, b) (mit Namen
    c(name=a)), ein Element ohne Namen als dieses Element, ein Baustein geschachtelt, ein Tarif als
    tax_tariff(file="<Dateiname>")."""
    import datetime
    import os
    from ._sim_tax_tariff import SimLevTaxTariff
    if v is None:
        return "NULL"
    if _grid_baustein(v) is not None:
        return _grid_kurztext(v)
    if isinstance(v, SimLevTaxTariff):
        return "tax_tariff(file=%s)" % _grid_wert(os.path.basename(str(v["file"])))
    if v is pd.NA or v is pd.NaT or (isinstance(v, np.datetime64) and np.isnat(v)):
        return "NA"
    if isinstance(v, (datetime.datetime, np.datetime64)):
        ts = pd.Timestamp(v)
        v = ts.strftime("%Y-%m-%d" if ts == ts.normalize() else "%Y-%m-%d %H:%M:%S")
    elif isinstance(v, datetime.date):
        v = v.strftime("%Y-%m-%d")
    if isinstance(v, pd.DataFrame):
        v = {str(c): v[c].tolist() for c in v.columns}
    elif isinstance(v, pd.Series):
        v = {str(k): e for k, e in v.items()} if not isinstance(v.index, pd.RangeIndex) else v.tolist()
    if isinstance(v, Mapping):
        return "c(%s)" % ", ".join("%s=%s" % (k, _grid_wert(e)) for k, e in v.items())
    if isinstance(v, (list, tuple, np.ndarray)):
        vals = list(np.ravel(v)) if isinstance(v, np.ndarray) else list(v)
        if len(vals) == 1:
            return _grid_wert(vals[0])
        return "c(%s)" % ", ".join(_grid_wert(e) for e in vals)
    if isinstance(v, str):
        return '"%s"' % v.replace("\\", "\\\\").replace('"', '\\"')
    if isinstance(v, (bool, np.bool_)):
        return "TRUE" if v else "FALSE"
    s = _fmt.as_character(v)
    return "NA" if s is None else str(s)


def _grid_kurztext(x):
    """Kurztext eines Bausteins, ``""`` für ``None`` (R: ``.grid_kurztext``)."""
    import warnings
    if x is None:
        return ""
    e = _grid_baustein(x)
    pf = _GRID_PFLICHT.get(e, ())
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        std = _ext("_pla_sim_blocks" if e == "dca_plan" else "_sim_blocks", e)(**{k: x[k] for k in pf})
    teile = []
    for k, v in x.items():
        w = _grid_wert(v)
        if k in pf or k not in std or w != _grid_wert(std[k]):
            teile.append("%s=%s" % (k, w))
    return "%s(%s)" % (e, ", ".join(teile))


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
            als Listen-Spalte, z. B. ``{"tax": [tax_profile(), tax_profile(church_tax=9)]}``; seit 1.7.1 auch ein
            einzelner Baustein ohne Liste, ``{"tax": tax_profile()}``, ein Rasterpunkt wie die Liste mit einem
            Element). Unbekannte Pfade und die alten Einzelargumente (z. B. ``balance_unit``) ergeben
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
        DataFrame: Rasterspalten (Listen-Spalten als Text "a/b"; seit 1.7.1 eine Spalte mit Bausteinen als Kurztext,
        in R, Python und Julia gleich: Name des Erzeugers und in Klammern die Felder, deren Wert vom Standardbaustein
        abweicht (Erzeuger ohne Argumente; bei Pflichtargumenten stehen diese immer im Text), als ``feld=wert`` in
        der Reihenfolge der Felder, z. B. ``"tax_profile()"``, ``"tax_profile(church_tax=9)"``,
        ``"sim_costs(order_fee=5)"``, ``"split_rule(thresh=c(20, 110))"``; ohne Baustein ``""``; bis 1.7.0 das
        Objekt), die Kennzahlen aus ``metrics`` (bei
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
    from ._ueb_sim_blocks import _sim_check_names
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
    # seit 1.7.0: Hinweise und Warnungen der Läufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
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
        # seit 1.7.1 eine Spalte mit Bausteinen als Kurztext (_grid_kurztext; ohne Baustein ""), bis 1.7.0 das Objekt
        if col.dtype == object and any(_grid_baustein(v) is not None for v in col):
            col = np.array([_grid_kurztext(v) if v is None or _grid_baustein(v) is not None else v for v in col],
                           dtype=object)
        elif col.dtype == object and any(_is_list_value(v) for v in col):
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
        # seit 1.7.0 auch eigene Kennzahlen aus metrics (allgemeines Format, 4 gültige Stellen)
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
        # seit 1.7.0: Hebel mit Knock-out (Totalverlust, cagr -1)
        if "knockout" in x.columns and x["knockout"].to_numpy(dtype=bool).any():
            kom = x["knockout"].to_numpy(dtype=bool)
            out.append(_fmt.sprintf("Knock-out (Totalverlust, cagr -100 %%): Hebel %s\n",
                                    ", ".join(_fmt.format(x["leverage"].to_numpy(dtype=np.float64)[kom]))))
        if "leverage" in x.columns:
            # seit 1.7.0 aus den vorhandenen Zeilen (bis 1.6.6 der Wert beim Erzeugen, auch für eine Auswahl)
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
    _sens_metric_check(x, metric, "plot.SimLevSensitivity")   # seit 1.7.0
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
        # seit 1.7.0 nur bei Kennzahlen mit Richtung: Maximum bzw. Minimum, beschriftet (bis 1.6.6 immer Maximum)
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
            der Termin liegt (0 = letzter Tag; ``rebalance_plan(anchor = "end", days = offset + 1)``). Ganze Zahlen von 0 bis 30, da ``days`` nur 1 bis 31 annimmt (sonst Fehler). ``None``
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
    out = list(_par_lapply(list(range(len(rows))), lambda i: _lauf_sammeln(run, i), cores))   # seit 1.7.0 gesammelt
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
        mit Hinweis, wenn mehrere Hebel mit dem besten Wert gleichauf liegen, Abstand höchstens 1e-12 mal das Größere aus 1 und den Beträgen der Werte, z. B.
        die Sharpe Ratio ohne Finanzierungskosten und ohne risikolosen Zins) und ``kind = "leverage"``. Mit Sparplan (``sim_args``) ist ``cagr``
        geldgewichtet (XIRR). Ausgabe und Grafik über ``print()`` und ``plot()``.

        Seit 1.7.0: Fällt eine Tagesrendite der Hebelreihe auf -100 % oder darunter (Knock-out), bleibt die Reihe
        danach bei 0. Die Spalte ``knockout`` ist dann wahr, ``cagr`` ist -1 (statt einer Rechnung mit dem Rest 1e-8),
        es erscheint eine Warnung, und der Hebel kann nicht optimal sein. Der Sharpe-optimale Hebel liegt bei täglich
        zurückgesetztem Hebel ohne Spread rechnerisch am Rand des Rasters: Mittel und Schwankung der Tagesrendite wachsen etwa
        linear mit dem Hebel L, die Sharpe Ratio ist näherungsweise a + b / L mit b proportional zu Zins minus TER
        minus risikolosem Zins und damit monoton in L (b > 0: kleinster Hebel, etwa mit ``rate = 3`` und ohne
        risikolosen Zins; b < 0: größter Hebel, etwa mit ``expense = 0.5``; b = 0: alle gleichauf, ``NA``). Mit Spread gilt das je Abschnitt mit eigenem b (der Spread wirkt nur auf den finanzierten bzw. leerverkauften Anteil): die Sharpe Ratio hat bei L = 1 einen Knick, und das Optimum kann dort im Inneren des Rasters liegen. Liegt er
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
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    from ._gnu_data_prep import _sl_sort_date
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
        from ._sim_config import asset_config, create_strategy
        strategy = create_strategy(LEV=asset_config(asset_class="etf", trading="bnh", partial_exemption=30))
    simulation = _simulation()
    dts = _to_date(data["date"], "data$date")
    extra = [c for c in data.columns if str(c) != "date"]

    # seit 1.7.0: die Hebelreihe trägt die Handelstage des Index (Attribut filled an simulation(); ein Knock-out
    # ändert den Kalender nicht), Einträge von filled für die übrigen Spalten bleiben
    hd = _lev_handel(fn, data, index) if len(data) else np.zeros(0, dtype=bool)
    fl = pd.DataFrame({"LEV": ~hd})
    fm = data.attrs.get("filled") if isinstance(data, pd.DataFrame) else None
    if isinstance(fm, pd.DataFrame) and len(fm) == len(data):
        for c in extra:
            if c in [str(x) for x in fm.columns]:
                fl[c] = np.asarray(fm[c], dtype=bool)

    # seit 1.7.0: Läufe ab der ersten Zeile mit Zins (davor hat die Hebelreihe keinen Wert)
    z0 = _lev_k0(data, rate) if len(data) else 0
    fl = fl.iloc[z0:].reset_index(drop=True)

    def run(L):
        lev = _lev_reihe(data, index, L, rate, expense, spread, 100, hd)[z0:]
        # seit 1.7.0 im Kern (stu_lev_series): Werte <= 0 als 1e-8, dazu 1 = Knock-out (ein Wert <= 0)
        lo = np.empty(int(len(lev) + 2))
        _cext.stu_lev_series(np.ascontiguousarray(np.asarray(lev, dtype=np.float64).ravel()), lo)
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
        # seit 1.7.0: Knock-out als zweites Element (unten Spalte knockout, cagr -1 statt der Rechnung mit dem Rest 1e-8)
        return (_as_series(metrics(res)), ko)
    out = list(_par_lapply(list(leverages), lambda L: _lauf_sammeln(run, L), cores))   # seit 1.7.0 gesammelt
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
    # seit 1.7.0: Hebel mit Knock-out mit Warnung, von der Wahl des optimalen Hebels ausgenommen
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
            from ._gnu_util import _message
            _message(chk_msg("b2b.lev_gleichauf", fn, k))
            return _NA
        idx = int(b[0])
        return lv[idx - 1]
    opt = {"cagr": best("cagr"), "sharpe": best("sharpe")}
    tab.attrs["optimal"] = pd.Series(opt, dtype=np.float64)
    # seit 1.7.0: Hinweis, wenn der Sharpe-optimale Hebel am Rand des Rasters liegt (bei täglich zurückgesetztem
    # Hebel rechnerisch der Regelfall, siehe Hilfe)
    so = float(opt["sharpe"])
    if not math.isnan(so) and len(set(lv.tolist())) > 1 and (so == lv.min() or so == lv.max()):
        from ._gnu_util import _message
        _message(chk_msg("k.lev_rand", fn, _fmt.format(so)[0]))
    if not ok.all():
        tab.attrs["failed"] = pd.DataFrame({"leverage": leverages[~ok],
                                            "error": np.array([o for o in out if isinstance(o, str)], dtype=object)})
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# Spalten einer Sensitivitätstabelle (seit 1.7.0): Varianten bzw. Hebel und Knock-out; Kennzahlen von
# bootstrap_study_metrics(); alle übrigen sind eigene Kennzahlen aus metrics
_SENS_STRUKTUR = ("frequency", "offset", "band", "band_type", "leverage", "knockout")
_SENS_STANDARD = ("cagr", "ttwror", "final_value", "max_drawdown", "avg_drawdown", "dd_q50", "dd_q90", "ulcer_index",
                  "longest_drawdown", "sharpe", "sortino", "calmar", "omega", "mean", "sd", "skewness", "kurtosis",
                  "lpm", "hpm", "taxes", "trades")


def _sens_metric_check(x, metric, fn):
    """``metric`` muss eine Kennzahl-Spalte sein (seit 1.7.0; Paketmeldung mit den möglichen Namen)."""
    mc = [c for c in x.columns if c not in _SENS_STRUKTUR and x[c].dtype.kind in "biuf"]
    if not isinstance(metric, str) or metric not in mc:
        chk_stop("b9.sens_metric", fn, str(metric), ", ".join(mc))
    return metric


def _lev_opt1(x, k):
    """Optimaler Hebel einer Kennzahl aus den vorhandenen Zeilen (seit 1.7.0 auch im Druck): Knock-out zählt nicht,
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
    """Bester Hebel (seit 1.7.0 im Kern, stu_lev_best): which.max (1-basiert, 0 = kein Wert) und 1 =
    mehrere Werte gleichauf mit dem besten (Regel ``_near_eq``; NA zählt nicht)."""
    o = np.empty(2)
    _cext.stu_lev_best(np.ascontiguousarray(np.asarray(v, dtype=np.float64).ravel()), 1e-12, o)
    return o


# plot.SimLevSensitivity (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_sens, "SimLevSensitivity")``
from ._iau_svg import _plot_method  # noqa: E402

SimLevSensitivity.plot = _plot_method(_plot_sens, "SimLevSensitivity")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["sensitivity_grid", "sensitivity_rebalancing", "sensitivity_leverage", "SimLevSensitivity"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_sensitivity import _NA  # noqa: E402
from ._kon_sensitivity import _lev_scalar, _lev_check, _to_date, _lev_handel, _lev_reihe  # noqa: E402
from ._sim_sensitivity import _simulation  # noqa: E402
from ._ueb_sensitivity import _sens_best_line  # noqa: E402

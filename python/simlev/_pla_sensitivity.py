"""Parameterstudien um ``simulation()`` (R: ``pla_sensitivity.R``).

- :func:`planning_lumpsum_vs_dca`           Einmalanlage gegen gestreckten Einstieg

Diese Datei enthält:
  _ls_summary()
  SimLevLumpSum()  Ergebnis von :func:`planning_lumpsum_vs_dca` (R-Klasse ``SimLevLumpSum``).
  _seq_date_2nd()
  _r_num_str()
  _report_get()
Hüllen im Modul simlev._ext: src/_ext_pla_research.cpp (Rechenarten des Bereichs).
"""
from __future__ import annotations

import importlib
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._pla_sim_base import _memo_seed_dates  # Prüf-Cache je Studie (seit 1.5.1)
from ._sim_base import _study_scope  # Prüf-Cache je Studie (seit 1.5.1)
from ._r import fmt as _fmt
from ._r.parallel import par_lapply as _par_lapply
from ._stu_util import _laeufe_ausgeben, _lauf_sammeln
from ._pla_param_search import _seq_by
from ._gnu_util import _ext
from . import _ext as _cext  # Bindungen der Rechenarten
from ._r.rformat import r_format1  # seit 1.7.0 (cash_rate)
from ._kon_backcast import _fill_locf
from ._ipr_pruefen import chk_col_nofactor, chk_int1, chk_max, chk_msg, chk_num1, chk_scalar, chk_stop
from ._ipr_pruefen import SL_MAX_JAHRE, SL_MAX_MONATE  # seit 1.6.4

__all__ = ["planning_lumpsum_vs_dca", "SimLevLumpSum"]

from ._stu_sensitivity import _RFrame


def _ls_summary(adv):
    """Kennzahlen von planning_lumpsum_vs_dca aus den Vorsprüngen (R ``.ls_summary``, seit 1.6.5 eigene Funktion;
    seit 1.7.0 im Kern, kon_ls_summary)."""
    adv = np.ascontiguousarray(np.asarray(adv, dtype=np.float64).ravel())
    o = np.empty(6)
    _cext.kon_ls_summary(adv, float(adv.size), 1e-12, o)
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
# Lump Sum vs. DCA
# ─────────────────────────────────────────────────────────────────────────────

def _seq_date_2nd(s, by):
    """``seq.Date(s, by = "<k> <einheit>", length.out = 2)[2]`` (POSIXlt-Normalisierung; seit 1.7.0 C-Kern
    ``sl_kal_seq_month``)."""
    from ._pla_util import _kal_seq_month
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
        Verlust), alle als Anteil; ein Start mit |``advantage``| höchstens 1e-12 ist ein Gleichstand und zählt
        weder als Gewinn noch als Verlust (auch nicht in ``win_rate``); Attribut ``settings``.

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
          am Horizont plus Cash. Jedes Asset behält so seine eigenen Gewichte. Gleich heißt: Abweichung höchstens
          1e-9 mal das Größere aus 1 und der Stückzahl am Ende der Einstiegsphase.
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
    # seit 1.7.0: Zins auf den noch nicht gezahlten Betrag des Sparplans (Prozent p. a., Konvention wie simulation())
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
    cmod = importlib.import_module("simlev._sim_config")
    wraps = cmod._strategy_wrappers(strategy)   # Fonds-Wrapper: Asset-Name ist keine Kursspalte (_strategy_columns)
    # seit 1.7.0: jeder Monatserste des Kalenders ist ein Starttermin; der Lauf beginnt am ersten Handelstag ab diesem
    # Tag im selben Monat (Zeile mit mindestens einem Kurs der Strategie). Bis 1.6.6 nur Monatserste, die eine
    # Datenzeile sind (auf Handelstagsdaten nie im Januar oder Mai; mit Zeilen ohne Kurs am Ersten ein Abbruch)
    # seit 1.6.5: ein Start zählt, wenn sein Fenster am letzten Datentag endet (ab max(d) + 1 gerechnet)
    last_ok = _seq_date_2nd(d.max() + np.timedelta64(1, "D"), "-" + _r_num_str(horizon) + " years")
    kcols = [c for c in cmod._strategy_columns(strategy) if c in data.columns]
    o = np.empty(int(2 * d.size + 1))
    x_sd = np.concatenate([dn.astype(np.float64)] + [data[c].to_numpy(dtype=np.float64) for c in kcols])
    x_sd = np.ascontiguousarray(np.asarray(x_sd, dtype=np.float64).ravel())
    _cext.pla_ls_start_dates(x_sd, float(d.size), float(len(kcols)), float(_days(np.atleast_1d(last_ok))[0]), o)
    m = int(o[0])
    starts = o[1:1 + m].astype(np.int64).astype("datetime64[D]")
    s0 = o[1 + d.size:1 + d.size + m].astype(np.int64).astype("datetime64[D]")
    if not len(starts):   # seit 1.6.4 vor seq (vorher "wrong sign in 'by' argument")
        chk_stop("rs.horizont_kurz", fn)
    sel = _seq_by(1, len(starts), step)
    starts, s0 = starts[sel.astype(np.int64) - 1], s0[sel.astype(np.int64) - 1]
    # seit 1.7.0: mit liquidate = True exakt, wenn die Liquidation nichts kostet (ohne Steuer, Ordergebühr und
    # Spread): der Tag der Liquidation zählt dann nicht zur Prüfung der Stückzahlen (bis 1.6.6 stets die Näherung)
    costs = sim_args.get("costs")
    liq_frei = (sim_args.get("liquidate") is True and sim_args.get("tax") is None
                and (costs is None or costs.get("order_fee") is None)
                and all(a.get("spread") is None or a.get("spread") == 0 for a in strategy.values()))
    # seit 1.7.0: das DCA-Depot liquidiert nie schon am Ende der Einstiegsphase (es wird bis zum Horizont
    # fortgeschrieben; in der Näherung enthält der Index der Einmalanlage deren Liquidation am Horizont, die Kosten
    # zählten sonst doppelt)
    dargs = dict(sim_args, liquidate=False) if sim_args.get("liquidate") is True else sim_args
    simulation = _simulation()
    result_index = _ext("_aus_withdrawal", "result_index")
    wmod = importlib.import_module("simlev._sim_wrapper")
    to_frame = _ext("_ipr_sim_base", "_to_frame")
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

    o_rm = np.empty(1)
    x_rm = np.ascontiguousarray(np.asarray([float(amount), float(months)], dtype=np.float64).ravel())
    _cext.pla_ratio(x_rm, 0.0, o_rm)
    rate_m = float(o_rm[0])   # amount / months im Kern (pla_ratio)

    def run(ss):
        s, s1 = ss
        e = _seq_date_2nd(s, hz) - np.timedelta64(1, "D")
        e_dca = _seq_date_2nd(s, mo) - np.timedelta64(1, "D")
        w = data[(d >= s1) & (d <= e)].reset_index(drop=True)
        ls = simulation(w, strategy, start_value=amount, **sim_args)
        wd = data[(d >= s1) & (d <= e_dca)].reset_index(drop=True)
        from ._pla_sim_blocks import dca_plan
        dp = dca_plan(value=rate_m, span=1, unit="month", skip=True)
        # seit 1.7.0: kostet die Liquidation nichts, liquidiert das DCA-Depot nicht schon am Ende der Einstiegsphase
        dca = simulation(wd, strategy, start_value=rate_m, dca=dp, **dargs)
        if cash_rate != 0:
            # seit 1.7.0: Zinsen des noch nicht gezahlten Betrags (Kern pla_ls_open_interest), mit der letzten Rate angelegt
            dts = np.asarray(dca["dates"]).astype("datetime64[D]")
            o_ex = np.empty(1)
            x_ex = np.concatenate([[float(amount), rate_m], np.asarray(dca["invested"], dtype=np.float64),
                                   _days(dts).astype(np.float64)])
            x_ex = np.ascontiguousarray(np.asarray(x_ex, dtype=np.float64).ravel())
            _cext.pla_ls_open_interest(x_ex, float(dts.size), float(cash_rate), float(months), o_ex)
            dp["extra"] = float(o_ex[0])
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
        # seit 1.7.0 im Kern (pla_ls_dca_end): Stückzahlen der Einmalanlage ab Zeile k konstant, dann hält
        # das DCA-Depot seine Stückzahlen (Summe über die Anlagen), sonst letzter DCA-Wert mal Indexentwicklung
        xs = [np.concatenate([np.asarray(_report_get(ls["report"], a, "worth"), dtype=np.float64)[rows],
                              np.asarray(px(a, ixd[rows], navs), dtype=np.float64)]) for a in assets]
        xs += [np.array([_report_get(dca["report"], a, "worth")[nd - 1], px(a, ddates[nd - 1:nd], navs)[0],
                         px(a, ixd[-1:], navs)[0], _report_get(dca["report"], a, "money")[nd - 1]], dtype=np.float64)
               for a in assets]
        xs.append(np.array([dw[-1], ixv[-1], ixv[k]], dtype=np.float64))
        # seit 1.7.0: Liquidation mit Kosten (nicht frei) stets über die Näherung (die Stückzahlen der Einmalanlage
        # zeigen die Kosten am Horizont nicht; der Sparplan-Lauf liquidiert nicht)
        o = np.empty(2)
        x_xs = np.ascontiguousarray(np.asarray(np.concatenate(xs), dtype=np.float64).ravel())
        _cext.pla_ls_dca_end(x_xs, float(len(assets)), float(rows.size),
                             1.0 if (sim_args.get("liquidate") is True and not liq_frei) else 0.0, o)
        return (float(np.asarray(ls["worth"], dtype=np.float64)[-1]), float(o[1]), bool(o[0] == 1))
    # seit 1.7.0: Hinweise und Warnungen der Läufe gesammelt, jeder Text einmal mit Anzahl (bis 1.6.6 verworfen)
    res = list(_par_lapply(list(zip(starts, s0)), lambda s: _lauf_sammeln(run, s), cores))
    ww = _laeufe_ausgeben(res)
    res = [o["v"] for o in res]
    lump = np.array([r[0] for r in res], dtype=np.float64)
    dcav = np.array([r[1] for r in res], dtype=np.float64)
    exact = np.array([r[2] for r in res], dtype=bool)
    adv = np.empty(int(lump.size))
    x_adv = np.ascontiguousarray(np.asarray(np.concatenate([lump, dcav]), dtype=np.float64).ravel())
    _cext.pla_ratio(x_adv, 1.0, adv)   # lump / dcav - 1 im Kern (pla_ratio)
    tab = SimLevLumpSum({"start": starts, "lump_sum": lump, "dca": dcav, "advantage": adv, "exact": exact})
    # seit 1.6.5: Fast-Gleichstand |advantage| <= 1e-12 (Regel _near_eq) weder vorn noch
    # hinten
    tab.attrs["summary"] = _ls_summary(adv)
    tab.attrs["settings"] = {"amount": amount, "months": months, "horizon": horizon}
    if ww is not None:
        tab.attrs["warnings"] = ww
    return tab


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["planning_lumpsum_vs_dca", "SimLevLumpSum"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_sensitivity import _to_date, _days  # noqa: E402
from ._sim_sensitivity import _simulation  # noqa: E402
from ._stu_sensitivity import _args_set, _sens_check_sim, _e2_sim_args, _sens_check_common  # noqa: E402

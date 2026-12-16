"""Phasen 1 und 2 von ``simulation()``: Eingabeprüfung, Datenvorbereitung, ``sim_mem``, Termine und Plan
(nachgebildet aus ``r/R/sim_validate.R`` und ``r/R/sim_prepare.R``; Julia: ``sim_phases.jl``).
"""
from __future__ import annotations

import math
from typing import Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._sim_dates import year_of
from ._kon_util import fmt_date
from ._r.rformat import r_as_character, r_format1, r_round
from ._r.rnum import r_median, r_sum
from ._ipr_pruefen import _match_arg
from ._sim_config import _SL_ANTEIL_TOL as _ANTEIL_TOL   # seit 1.7.0: eine Schwelle mit summary(strategy)
from ._sim_tax_tariff import SimLevTaxTariff, tax_tariff
from ._sim_config import AssetConfig, _asset_list_fields, _is_wrapper, _strategy_columns, _strategy_wrappers
from ._sim_blocks import SimLevSplitRule
from ._ipr_pruefen import (_finite_num, _to_float, chk_bool1, chk_col_nona, chk_col_signal, chk_col_type, chk_msg, chk_name1,
                       chk_num1, chk_range_text, chk_scalar, chk_stop, chk_tage_ab1)
from ._sim_wrapper import _nav_raw, _wrapper_nav_calc
from ._r.rnum import NA_REAL as NA  # fehlender Wert (nan)
from ._sim_base import (
    _FEE, _Frame, _TariffEnv, _as_date, _cat, _check_taxable_income, _date_or_fail, _fee_spec, _filled_matrix,
    _is_true, _message, _num_vec, _r_strptime_ymd, _sched_spec, _sp, _stop, _warn
)
from ._kon_sim_base import _memo_arr, _memo_set, _memo_slice, _is_bool, _isna
from ._gnu_util import _is_num
from ._ipr_sim_base import _to_frame


# ═══════════════════════════════════════════════════════════════════════════
# Phase 1: Eingabeprüfung (sim_validate.R)
# ═══════════════════════════════════════════════════════════════════════════

def _sim_check_asset_fields(a: dict, nm: str) -> None:
    """Felder eines Assets der Strategie prüfen (seit 1.6.4; R ``.sim_check_asset_fields``): Listen-Assets gehen
    durch dieselben Regeln wie ``asset_config()``. Meldungen mit ``"simulation: Asset '<name>'"``."""
    from ._sim_config import _is_date_like, _to_date
    w = "simulation: Asset '%s'" % nm
    if a.get("share") is None:
        chk_stop("fehlt", w, "share")
    s = chk_scalar(a.get("share"))   # bei 1 < share <= 100 wertfreier Hinweis (seit 1.6.4)
    if _finite_num(s) and 1 < _to_float(s) <= 100:
        chk_stop("ke.zahl_bereich_prozent", w, "share", chk_range_text(0, 1, lo_open=True))
    chk_num1(a.get("share"), w, "share", lo=0, hi=1, lo_open=True)
    chk_num1(a.get("spread"), w, "spread", lo=0, null_ok=True)
    if a.get("spread") is not None:   # seit 1.7.0 Grenze 200, Warnung über 20
        from ._sim_config import _pruef_spread
        _pruef_spread(float(chk_scalar(a.get("spread"))), w)
    chk_num1(a.get("partial_exemption"), w, "partial_exemption", lo=0, hi=100, null_ok=True)
    if a.get("deliverable") is not None:   # Feld fehlt: Standard FALSE
        chk_bool1(a.get("deliverable"), w, "deliverable")
    st = a.get("start")
    if st is not None and (not _is_date_like(st) or _to_date(st) is None):
        chk_stop("datum", w, "start")
    chk_name1(a.get("signal_buy"), w, "signal_buy", null_ok=True)
    chk_name1(a.get("signal_sell"), w, "signal_sell", null_ok=True)


def _frac_warn_col(fr: _Frame, col: str, arg: str, hi: float) -> None:
    if not fr.is_numeric(col):
        return
    v = fr.get(col)
    v = v[~np.isnan(v) & (v != 0)]
    if v.size == 0:
        return
    m = r_median(v)
    if math.isfinite(m) and 0 < m < hi:
        _warn(chk_msg("e.prozent_spalte", arg, col, r_format1(m), r_format1(m), r_format1(m * 100)))


def _tax_rates(rate, church_tax, guenstigerpruefung, marginal_rate, include_soli, soli_rate, who, *, details=False,
               tariff_on=False):
    """Steuersätze aus Abgeltungsteuer, Kirchensteuer und Günstigerprüfung (R: ``.tax_rates``).

    Gemeinsamer Helfer von ``simulation()`` (``_sim_check_inputs``) und ``withdrawal_simulation()``: Satz der
    Abgeltungsteuer mit Kirchensteuer (§ 32d Abs. 1 EStG), Prozentangaben als Anteile und effektiver Satz der
    Günstigerprüfung (einmal je Lauf mit dem Grenzsteuersatz aus ``income_rate()``). Rechenfolge, Warnungen und
    Druck wie in R; Meldungen beginnen mit ``who``. Ergebnis: dict ``tax_rate``, ``marginal_tax_rate``,
    ``soli_rate_income_tax`` (Anteile), ``effective_tax_rate``, ``church_k``, ``soli_factor_income``.
    """
    # seit 1.7.0 im Kern (research_vec op 36); Fall 0 keine Prüfung, 1 ohne Grenzsteuersatz, 2 persönlicher Satz
    # günstiger, 3 Abgeltungsteuer bleibt
    from ._gnu_signals_core import research_vec as _rvec
    nan = float("nan")
    o = _rvec(36, [], [float(rate), nan if church_tax is None else float(church_tax), 1.0 if bool(guenstigerpruefung) else 0.0,
                       nan if marginal_rate is None else float(marginal_rate), 1.0 if bool(include_soli) else 0.0,
                       float(soli_rate), 1.0 if tariff_on else 0.0], 8)
    tax_rate, effective_tax_rate = float(o[0]), float(o[3])
    marginal_tax_rate = None if marginal_rate is None else float(o[1])
    soli_rate_income_tax, church_k, soli_factor_income = float(o[2]), float(o[4]), float(o[5])
    if o[7] == 1:
        _warn(chk_msg("m.tax_rates_2", who, r_as_character(r_round(tax_rate * 100, 2))))
    elif o[7] == 2 and details:
        _cat(_sp("\u2550\u2550\u2550 G\u00fcnstigerpr\u00fcfung aktiv \u2550\u2550\u2550\n  Pers\u00f6nlicher Steuersatz: "
                 "%.2f%%\n  Effektiver Steuersatz: %.2f%% (statt %.2f%% Abgeltungsteuer)\n  Ersparnis: %.2f "
                 "Prozentpunkte\n\n", marginal_tax_rate * 100, effective_tax_rate * 100, tax_rate * 100,
                 (tax_rate - effective_tax_rate) * 100))
    elif o[7] == 3 and details:
        _cat(_sp("\u2550\u2550\u2550 G\u00fcnstigerpr\u00fcfung gepr\u00fcft \u2550\u2550\u2550\n  Pers\u00f6nlicher "
                 "Steuersatz: %.2f%%\n  Abgeltungsteuer: %.2f%% \u2192 bleibt g\u00fcnstiger\n\n",
                 float(o[6]) * 100, tax_rate * 100))
    return {"tax_rate": tax_rate, "marginal_tax_rate": marginal_tax_rate, "soli_rate_income_tax": soli_rate_income_tax,
            "effective_tax_rate": effective_tax_rate, "church_k": church_k, "soli_factor_income": soli_factor_income}


def _sim_handel_auto(cols, day) -> np.ndarray:
    """Handelstage nach der Regel auto der Indikatoren (Kern trading_mask, Modus auto, Regel "nur mit Wert"): eine
    Zeile zählt, wenn mindestens eine der Kursspalten ``cols`` dort handelt (seit 1.7.0; R .sim_check_inputs)."""
    from ._gnu_indicators import _HANDEL, _MASK
    from ._ind_indicators import _mask
    d = np.asarray(day, dtype=np.float64)
    handel = np.zeros(d.size, dtype=bool)
    for v in cols:
        mk, _, _ = _mask(np.asarray(v, dtype=np.float64), None, d, _MASK["auto"], _HANDEL["wert"])
        handel |= mk != 0
    return handel


def _sim_nohandel(nms, isna_of, pre_filled, fc, fa_m, fa_cols):
    """Tage ohne eigenen Handel je Anlage (seit 1.7.0; dict Anlage -> bool je Zeile, True = handelt nicht): Tage
    ohne Handel des Depots, NA im Kurs und das Attribut filled der Spalte; None, wenn alle Anlagen an jedem Handelstag
    des Depots handeln (Kern wie bisher) oder nur eine Anlage (R .sim_nohandel)."""
    if len(nms) < 2:
        return None
    out = {}
    need = False
    for nm in nms:
        v = pre_filled | isna_of[nm]
        if nm in fc:
            v = v | (fa_m[:, fa_cols.index(nm)] == True)  # noqa: E712 (NA zählt nicht)
        out[nm] = v
        need = need or bool(np.any(v & ~pre_filled))
    return out if need else None


def _sim_nohandel_raster(nh: dict, src: np.ndarray) -> dict:
    """Tage ohne eigenen Handel je Anlage (_sim_nohandel, Datenzeilen) auf das Kalenderraster: src Quellzeile je Tag
    (-1 ohne Datenzeile: handelt nicht; R .sim_nohandel_raster)."""
    have = src >= 0
    out = {}
    for a, v in nh.items():
        g = np.ones(src.size, dtype=bool)
        g[have] = np.asarray(v, dtype=bool)[src[have]]
        out[a] = g
    return out


def _sim_check_inputs(data, strategy, start_value, details, dca_mode, dca_value, dca_days,
                      balance_mode, balance_days, balance_thresh, balance_thresh_type, tax_mode, tax_rate,
                      marginal_tax_rate, use_guenstigerpruefung, private_sale_threshold, sparer_pauschbetrag,
                      use_sparer_pauschbetrag, include_soli_on_income_tax, soli_rate_income_tax, base_rate,
                      fractions, risk_free, split_mode, split_thresh, event_col, church_tax,
                      order_fee, dca_fee, harvest_mode, taxable_income, tariff, liquidate=False) -> dict:
    """Phase 1 (``.sim_check_inputs``). ``tariff`` = Argument ``tax_tariff`` von ``_simulation_flat``; Werte aus
    den Bausteinen von ``simulation()`` (deren Prüfungen entfallen hier, Meldungen nennen die Bausteine; der
    flache Weg ohne Bausteine mit eigenen Prüfungen ist entfallen)."""
    tax_mode = _match_arg(tax_mode, ("none", "person"), "tax_mode")
    # seit 1.6.4 nur pandas.DataFrame wie R data.frame (bis 1.6.3 auch dict von Spalten), Meldung
    # ohne Klasse und mit der Umwandlung; der interne Rahmen _Frame (Aufrufe innerhalb von SimLev) gilt als Tabelle
    if not isinstance(data, (pd.DataFrame, _Frame)):
        _stop(chk_msg("a.m_sim_check_inputs", chk_msg("tabelle.formen")))
    if strategy is None or len(strategy) == 0:
        _stop(chk_msg("a.m_sim_check_inputs_2"))
    if not isinstance(strategy, Mapping) or any(k is None or str(k) == "" for k in strategy.keys()):   # 1.6.4: None
        _stop(chk_msg("a.m_sim_check_inputs_3"))
    from ._kon_data_prep import _rollen
    rollen = _rollen(data)   # seit 1.7.0: Rollen vor der Umwandlung (Signalspalten mit Rolle "ereignis")
    fr = _to_frame(data)   # meldet doppelte Spaltennamen
    # seit 1.6.4: .filled ist der interne Name der aufgefüllten Tage (bis 1.6.3 schaltete eine solche Spalte den
    # Handel still ab)
    if ".filled" in fr.names:
        chk_stop("spalte_intern", "simulation", ".filled")
    filled_attr = fr.filled_attr
    strat: dict = {}
    for k, a in strategy.items():
        nm = str(k)
        if not isinstance(a, Mapping):
            _stop(chk_msg("a.m_sim_check_inputs_6", nm))
        if not isinstance(a, AssetConfig):   # seit 1.6.4
            _asset_list_fields(a, nm, "simulation")
        strat[nm] = {k: chk_scalar(v) for k, v in a.items()}   # seit 1.6.4 Länge 1 wie Einzelwert
    cls_ok = ["etf", "etn", "etc", "certificate", "etn_standard", "etn_deliverable"]
    for nm, a in strat.items():
        ac = a.get("asset_class")
        if not isinstance(ac, str) or ac not in cls_ok:
            _stop(chk_msg("a.m_sim_check_inputs_7", nm, ", ".join(cls_ok[:4])))
        tr_ = a.get("tax_regime")
        if tr_ is not None and (not isinstance(tr_, str) or tr_ not in ("investment_fund", "capital_gains",
                                                                           "private_sale")):
            _stop(chk_msg("a.m_sim_check_inputs_8", nm, "tax = NULL"))
        at = a.get("trading")
        if not isinstance(at, str) or at not in ("bnh", "signal"):
            _stop(chk_msg("a.m_sim_check_inputs_9", nm))
        if a.get("wrapper") is not None:   # Fonds-Wrapper (_wra_wrapper.py)
            if not _is_wrapper(a["wrapper"]):
                _stop(chk_msg("a.m_sim_check_inputs_10", nm))
            if at != "bnh":
                _stop(chk_msg("a.m_sim_check_inputs_11", nm))
        _sim_check_asset_fields(a, nm)
    if "date" not in fr:
        chk_stop("a.date_fehlt", "simulation")   # seit 1.6.5 mit Hinweis
    # Fonds-Wrapper: Asset-Name ist keine Kursspalte; gebraucht werden die inneren Spalten (_strategy_columns)
    wraps = _strategy_wrappers(strat)
    coll = [w for w in wraps if w in fr.names]
    if coll:
        _stop(chk_msg("a.m_sim_check_inputs_12", coll[0]))
    miss = [nm for nm in _strategy_columns(strat) if nm not in fr]
    if miss:
        _stop(chk_msg("a.m_sim_check_inputs_13", "Kursspalte" if len(miss) == 1 else "Kursspalten", ", ".join("'%s'" % m for m in miss) + " " + ("fehlt" if len(miss) == 1 else "fehlen"), ", ".join(nm for nm in fr.names if nm != "date")))
    if fr.nrow < 1:
        _stop(chk_msg("a.m_sim_check_inputs_14"))
    kind = fr.kinds["date"]
    if kind == "factor":   # seit 1.6.4 kein Faktor als Datumsspalte (bis 1.6.3 still Text)
        chk_stop("spalte_faktor", "simulation", "date")
    if kind == "character":
        raw = fr.get("date")
        dd = np.array([NA if v is None else (NA if (z := _r_strptime_ymd(v)) is None else float(z)) for v in raw],
                      dtype=np.float64)
        bad = [i for i in range(len(raw)) if math.isnan(dd[i]) and raw[i] is not None]
        if bad:
            _stop(chk_msg("m.sim_check_inputs", bad[0] + 1))
        fr.set("date", dd, "date")
        _message("Hinweis: Spalte 'date' wurde von Text in Date umgewandelt.")
    elif kind == "posixct":
        fr.kinds["date"] = "date"
        _message("Hinweis: Spalte 'date' wurde von Datum-Uhrzeit in Date umgewandelt.")
    if fr.kinds["date"] != "date":
        _stop(chk_msg("a.m_sim_check_inputs_15"))
    dvals = fr.get("date")
    if np.isnan(dvals).any():
        _stop(chk_msg("m.sim_check_inputs_2", int(np.flatnonzero(np.isnan(dvals))[0]) + 1))
    chk_tage_ab1(dvals, "simulation: date")   # seit 1.7.0 kein Tag vor dem 01.01.0001
    fa_m, fa_cols, fa_n = _filled_matrix(filled_attr)
    resorted = False
    if np.any(np.diff(dvals) < 0):
        o = np.argsort(dvals, kind="stable")
        fr.take(o)
        resorted = True
        if fa_m is not None and fa_m.shape[0] == len(o):
            fa_m = fa_m[o, :]
        _message("Hinweis: 'data' war nicht aufsteigend nach Datum sortiert und wurde sortiert.")
    dvals = fr.get("date")
    dup_first = None
    n_dup = 0
    dates_ok = (_memo_arr("dates", dvals) is not None      # Studie: einmal je Datumsspalte ohne Meldung (seit 1.5.1),
                or _memo_slice("dates_full", dvals) is not None)   # Fenster eindeutiger Tage sind eindeutig
    if not dates_ok and len(dvals) > 1:
        # dvals ist hier aufsteigend und ohne NA: Dubletten stehen nebeneinander (seit 1.5.2 ohne Schleife)
        same = np.flatnonzero(np.diff(dvals) == 0)
        n_dup = int(same.size)
        if n_dup:
            dup_first = dvals[same[0] + 1]
    if dup_first is None and not dates_ok:
        _memo_set("dates", dvals, True)
    if dup_first is not None:
        _stop(chk_msg("m.sim_check_inputs_3", fmt_date(int(dup_first)), n_dup))
    # Fonds-Wrapper: Anteilswert je Wrapper-Asset aus den inneren Spalten (_wra_wrapper.py) als Kursspalte mit dem
    # Asset-Namen anhängen (NA vor dem Beginn und an Tagen ohne inneren Kurs); danach ist das Asset ein
    # gewöhnliches Asset ohne wrapper. splits gelten für die inneren Spalten, nicht für den Anteilswert.
    wrapper_navs = None
    if wraps:
        d_in = fr.copy()
        if fa_m is not None and fa_m.shape[0] == fr.nrow:
            d_in.filled_attr = pd.DataFrame(fa_m, columns=fa_cols) if fa_cols is not None else fa_m
        elif resorted:
            d_in.filled_attr = None
        sp = None
        if _is_true(split_mode) and split_thresh is not None:
            sp = SimLevSplitRule()
            sp["thresh"] = _num_vec(split_thresh)
        wrapper_navs = {nm: _wrapper_nav_calc(d_in, strat[nm]["wrapper"], sp, tag="Wrapper '%s'" % nm,
                                              who="simulation: Wrapper '%s'" % nm) for nm in wraps}
        dkey = {int(z): i for i, z in enumerate(fr.get("date"))}
        for nm in wraps:
            v = np.full(fr.nrow, NA)
            ndays, nnav = _nav_raw(wrapper_navs[nm])
            v[np.array([dkey[int(z)] for z in ndays], dtype=np.int64)] = nnav
            fr.set(nm, v, "numeric")
            del strat[nm]["wrapper"]
    nrow = fr.nrow
    if filled_attr is not None and fa_n != nrow:
        _warn(chk_msg("m.sim_check_inputs_4", fa_n, nrow))
        fa_m = None
    isna_of = {}   # NA-Maske je Asset (seit 1.6.3 einmal je Asset; nrow >= 1, also stets bool)
    for nm in strat:
        col = fr.get(nm)
        isna_of[nm] = np.isnan(col) if fr.is_numeric(nm) else np.array([_isna(v) for v in col], dtype=bool)
    pre_filled = np.zeros(nrow, dtype=bool)
    fc = []
    if fa_m is not None and fa_m.shape[0] == nrow and fa_cols is not None:
        fc = [nm for nm in strat if nm in fa_cols]
        if fc:
            real = np.zeros(nrow, dtype=np.int64)
            for nm in fc:
                real += (~fa_m[:, fa_cols.index(nm)] & ~isna_of[nm]).astype(np.int64)
            pre_filled = real == 0
    all_na = np.ones(nrow, dtype=bool)
    for nm in strat:
        all_na &= isna_of[nm]
    if all_na[0]:
        _stop(chk_msg("a.m_sim_check_inputs_16"))
    pre_filled = pre_filled | all_na
    # seit 1.7.0 ohne passendes Attribut filled die Regel auto der Indikatoren (Kern trading_mask, Modus auto, Regel
    # "nur mit Wert") je Anlage: eine Zeile, an der keine Anlage handelt, gilt als aufgefüllter Tag (R .sim_check_inputs)
    if not (fa_m is not None and fa_m.shape[0] == nrow and fa_cols is not None and fc) and nrow > 1 and \
            all(fr.is_numeric(nm) for nm in strat):
        neu = ~_sim_handel_auto([fr.get(nm) for nm in strat], dvals) & ~pre_filled
        if neu.any():
            pre_filled = pre_filled | neu
            _message(chk_msg("kal.sim_auto", "simulation", int(neu.sum())))
    # seit 1.7.0: Tage ohne eigenen Handel je Anlage (Attribut filled der Spalte, NA im Kurs, Tage ohne Handel des
    # Depots); nur wenn eine Anlage ab ihrem ersten Kurs an einem Handelstag des Depots nicht handelt (sonst None wie
    # bisher; R .sim_check_inputs). Die Regel auto der Indikatoren gilt nur für das Depot.
    nohandel = _sim_nohandel(list(strat), isna_of, pre_filled, fc, fa_m, fa_cols)
    for nm in strat:
        if not fr.is_numeric(nm):
            _stop(chk_msg("a.m_sim_check_inputs_17", nm))
        v = fr.get(nm)
        bad = np.flatnonzero(~np.isnan(v) & ~(np.isfinite(v) & (v > 0)))
        if bad.size:
            _stop(chk_msg("a.m_sim_check_inputs_18", nm, fmt_date(int(dvals[bad[0]]))))
        # seit 1.6.4: Kurse von 1e-100 bis 1e100 (sonst läuft die Stückzahl Geld / Kurs über)
        bad = np.flatnonzero(~np.isnan(v) & ((v < 1e-100) | (v > 1e100)))
        if bad.size:
            chk_stop("fa.kurs_bereich", "simulation", nm, fmt_date(int(dvals[bad[0]])))
        ok = np.flatnonzero(~np.isnan(v))
        if ok.size == 0:
            _stop(chk_msg("a.m_sim_check_inputs_19", nm))
        if ok.size < v.size:
            if ok[0] > 0:
                st0 = strat[nm].get("start")
                st_new = max(int(dvals[ok[0]]), int(dvals[0]) if st0 is None else _date_or_fail(st0))
                strat[nm]["start"] = st_new
                _message("Hinweis: '%s' hat erst ab %s Kurse; das Asset wird wie mit start = %s behandelt."
                         % (nm, fmt_date(int(dvals[ok[0]])), fmt_date(st_new)))
            n_gap = int(np.isnan(v).sum()) - int(ok[0])
            if n_gap > 0:
                _message("Hinweis: '%s': %d fehlende Kurse (NA) per LOCF gef\u00fcllt." % (nm, n_gap))
            idx = np.zeros(v.size, dtype=np.int64)
            idx[ok] = ok + 1
            idx = np.maximum.accumulate(idx)
            idx[idx == 0] = ok[0] + 1
            fr.cols[nm] = v[idx - 1]
    # seit 1.7.0 Signal- und Ereignisspalten wie logische: NA heißt kein Signal (Hinweis), 0/1 als True/False (an
    # aufgefüllten Tagen False, nie fortgeschrieben); andere Spalten prüft später chk_col_signal (R .sim_check_inputs)
    sig_cols = []
    for a in strat.values():
        if a.get("trading") == "signal":
            for c in (a.get("signal_buy"), a.get("signal_sell")):
                if c is not None and c not in sig_cols:
                    sig_cols.append(c)
    if event_col is not None and event_col not in sig_cols:
        sig_cols.append(event_col)
    for cc in sig_cols:
        if not (isinstance(cc, str) and cc in fr):
            continue
        kind = fr.kinds.get(cc)
        v = fr.get(cc)
        if kind == "numeric":
            vv = np.asarray(v, dtype=np.float64)
            na = np.isnan(vv)
            if not bool(np.all(na | (vv == 0) | (vv == 1))):
                continue
            wahr = ~na & (vv == 1)
        elif kind == "logical":
            na = np.array([_isna(x) for x in v], dtype=bool)
            wahr = np.array([(not n) and bool(x) for x, n in zip(v, na)], dtype=bool)
        else:
            continue
        if na.any():
            _message(chk_msg("kal.signal_na", "simulation", cc, int(na.sum()),
                             fmt_date(int(dvals[int(np.flatnonzero(na)[0])]))))
        if kind == "numeric" or na.any():
            out = np.empty(v.size if hasattr(v, "size") else len(v), dtype=object)
            out[:] = [bool(w) for w in wahr]
            fr.set(cc, out, "logical")
    # seit 1.7.0: Kauf-/Verkaufsspalten mit der Rolle "ereignis" (Einzeltag-Signale, series_roles()): ein Signal an einem
    # Tag ohne Handel gilt am nächsten Handelstag (Kern sl_kal_termin, lag 0; ohne Handelstag danach entfällt es)
    from ._sim_util import _kal_termin
    for cc in [c for c in dict.fromkeys(sig_cols) if c != event_col and rollen.get(c) == "ereignis"]:
        if not (isinstance(cc, str) and cc in fr) or fr.kinds.get(cc) != "logical":
            continue
        v = fr.get(cc)
        wahr = np.array([(not _isna(x)) and bool(x) for x in v], dtype=bool)
        w = np.flatnonzero(wahr & pre_filled)
        if not w.size:
            continue
        nr_ = wahr.size
        eff = _kal_termin(~pre_filled, nr_, 1, w + 1, 0)
        wahr[w] = False
        e = eff[eff <= nr_]
        wahr[e - 1] = True
        out = np.empty(nr_, dtype=object)
        out[:] = [bool(x) for x in wahr]
        fr.set(cc, out, "logical")

    if start_value is None or (_is_num(start_value) and math.isnan(float(start_value))):
        start_value = 10000.0
        _message("Hinweis: start_value ist NULL oder NA; verwendet wird der Standardwert 10000 EUR.")
    if not _is_num(start_value) or start_value <= 0:
        _stop(chk_msg("a.m_sim_check_inputs_20"))
    if start_value == float("inf"):   # seit 1.6.4 endlich (bis 1.6.3 still ein Depot von 0)
        chk_stop("zahl", "simulation", "start_value")
    start_value = float(start_value)
    # Steuer-, Kosten-, Termin- und Split-Angaben haben die Bausteine geprüft (die Prüfungen des flachen
    # Wegs sind entfallen); fractions und risk_free prüft simulation() selbst
    tax_rate = float(tax_rate)
    if church_tax is not None:
        church_tax = float(church_tax)

    # seit 1.6.4 liquidate und details wie fractions (bis 1.6.3 nach bool(): Text "FALSE" galt als wahr)
    for lg, v in (("fractions", fractions), ("liquidate", liquidate), ("details", details)):
        if not _is_bool(v):
            _stop(chk_msg("a.m_frac_warn", lg))
    # seit 1.6.4 risk_free: None, eine endliche Zahl oder ein Spaltenname mit Zahlen
    if risk_free is not None:
        if not ((_is_num(risk_free) and math.isfinite(float(risk_free))) or (isinstance(risk_free, str) and risk_free != "")):
            chk_stop("zahl_oder_spalte", "simulation", "risk_free")
        if isinstance(risk_free, str) and risk_free in fr:   # nur Zahlen (bis 1.6.3 Text/logisch umgewandelt)
            chk_col_type(fr, risk_free, "simulation", "numerisch")
            # seit 1.6.5: keine Lücken und Zinsen > -100 %
            chk_col_nona(fr, risk_free, "simulation")
            with np.errstate(invalid="ignore"):
                bad = np.flatnonzero(np.asarray(fr.get(risk_free), dtype=np.float64) <= -100)
            if bad.size:
                chk_stop("a.rf_spalte", "simulation", risk_free, int(bad[0]) + 1)
        if _is_num(risk_free) and float(risk_free) <= -100:   # seit 1.6.5 (M8)
            chk_stop("a.rf_zahl", "simulation")
    sparer_pauschbetrag = float(sparer_pauschbetrag)
    private_sale_threshold = float(private_sale_threshold)
    use_guenstigerpruefung = bool(use_guenstigerpruefung)
    include_soli_on_income_tax = bool(include_soli_on_income_tax)
    fractions = bool(fractions)
    use_sparer_pauschbetrag = bool(use_sparer_pauschbetrag)

    if _is_num(risk_free) and math.isfinite(float(risk_free)) and 0 < risk_free < 0.05:
        _warn(chk_msg("e.prozent_anteil", "simulation", "risk_free", r_format1(risk_free), r_format1(risk_free),
                      r_format1(risk_free * 100)))
    if isinstance(risk_free, str) and risk_free in fr:
        _frac_warn_col(fr, risk_free, "risk_free", hi=0.05)

    # taxable_income und tax_tariff nur aus income_tariff() in tax_profile(), also nur mit tax_mode = "person"
    tariff_on = taxable_income is not None and tax_mode == "person"
    tariff_env = None
    if tariff_on:
        y0, y1 = year_of(int(dvals.min())), year_of(int(dvals.max()))
        zv = _check_taxable_income(taxable_income, list(range(y0, y1 + 1)))
        if tariff is None:
            tt = tax_tariff()
        elif isinstance(tariff, SimLevTaxTariff):
            tt = tariff
        elif isinstance(tariff, str):
            tt = tax_tariff(file=tariff)
        else:
            _stop(chk_msg("a.m_frac_warn_2"))
        tariff_env = _TariffEnv()
        tariff_env.tariff = tt
        tariff_env.zve_all = zv["all"]
        tariff_env.zve = zv["by_year"]
        tariff_env.church_k = church_tax / 100 if (church_tax is not None and church_tax > 0) else 0.0
        tariff_env.use_gp = bool(use_guenstigerpruefung)

    def is_private(a):
        return (a.get("tax_regime") == "private_sale" or a.get("asset_class") == "etn_deliverable"
                or (a.get("asset_class") in ("etn", "etc") and _is_true(a.get("deliverable"))))
    has_private_sale = any(is_private(a) for a in strat.values())
    if has_private_sale and marginal_tax_rate is None and tax_mode == "person" and not tariff_on:
        _warn(chk_msg("a.m_is_private"))
    # Kirchensteuer, Prozent-Konvention und Günstigerprüfung: _tax_rates() (unten, nach der Gewichtssumme)
    if balance_thresh is not None:
        balance_thresh = float(balance_thresh) / 100
    balance_thresh_type = _match_arg(balance_thresh_type, ("absolute", "relative"), "balance_thresh_type")
    fee_order = _fee_spec(order_fee, "simulation", "order_fee")
    fee_dca = fee_order if dca_fee is None else _fee_spec(dca_fee, "simulation", "dca_fee")
    fees_on = fee_order is not None or fee_dca is not None
    _FEE.paid = 0.0
    if dca_mode:
        dca_value = float(dca_value)
    shares = [a.get("share") for a in strat.values()]
    total_weight = r_sum([NA if s is None else float(s) for s in shares], na_rm=True)
    if abs(total_weight - 1.0) > _ANTEIL_TOL:
        # seit 1.6.4 ohne die Eingabewerte (bis 1.6.3 "Aktuelle Gewichte: A=0.300, ..."); die Summe bleibt
        _stop(chk_msg("m.frac_warn_2", total_weight))
    # Steuersätze (Kirchensteuer, Prozent -> Anteil, Günstigerprüfung) im gemeinsamen Helfer (seit 1.1.0 auch für
    # withdrawal_simulation()); Rechenfolge, Warnungen und Druck wie bisher an dieser Stelle
    tr = _tax_rates(tax_rate, church_tax, use_guenstigerpruefung, marginal_tax_rate, include_soli_on_income_tax,
                    soli_rate_income_tax, "simulation", details=details, tariff_on=tariff_on)
    marginal_tax_rate = tr["marginal_tax_rate"]
    effective_tax_rate = tr["effective_tax_rate"]
    soli_factor_income = tr["soli_factor_income"]
    church_k = tr["church_k"]
    return {"data": fr, "strategy": strat, "tax_mode": tax_mode, "start_value": start_value,
            "marginal_tax_rate": marginal_tax_rate, "effective_tax_rate": effective_tax_rate,
            "soli_factor_income": soli_factor_income, "church_k": church_k, "tariff_env": tariff_env,
            "private_sale_threshold": private_sale_threshold, "sparer_pauschbetrag": sparer_pauschbetrag,
            "use_sparer_pauschbetrag": use_sparer_pauschbetrag, "fractions": fractions,
            "fee_order": fee_order, "fee_dca": fee_dca, "fees_on": fees_on, "order_fee": order_fee,
            "dca_mode": dca_mode, "dca_value": dca_value, "dca_days": dca_days,
            "balance_mode": balance_mode, "balance_days": balance_days,
            "balance_thresh": balance_thresh, "balance_thresh_type": balance_thresh_type,
            "base_rate": base_rate, "risk_free": risk_free, "harvest_mode": harvest_mode,
            "split_mode": split_mode, "event_col": event_col, "pre_filled": pre_filled, "nohandel": nohandel,
            "no_split": list(wraps), "wrappers": wrapper_navs if _is_true(details) else None}


# ═══════════════════════════════════════════════════════════════════════════
# Phase 2: Datenvorbereitung, sim_mem, Termine (sim_prepare.R)
# ═══════════════════════════════════════════════════════════════════════════

def _sim_prepare_data(fr: _Frame, pre_filled: np.ndarray, base_rate_flex, base_rate_data) -> dict:
    dates = fr.get("date")
    start_date = int(dates[0])
    stopp_date = int(dates[-1])
    # Basiszins-Spalte (seit 1.6.4): keine Kategorie, nur Zahlen (wie risk_free und
    # F5: Text ist ein Fehler; nur NA zählt als Zahlenspalte) und kein NA (bis 1.6.3
    # zählte NA als 0), auch nicht in einer Spalte nur aus NA
    if _is_true(base_rate_flex) and isinstance(base_rate_data, str) and base_rate_data in fr:
        k = fr.kinds[base_rate_data]
        if k == "factor":
            chk_stop("spalte_faktor", "simulation", base_rate_data)
        if not (k == "numeric" or (k == "logical" and all(_isna(v) for v in fr.get(base_rate_data)))):
            chk_stop("spalte_typ", "simulation", base_rate_data, chk_msg("typ.numerisch"))
        chk_col_nona(fr, base_rate_data, "simulation", chk_msg("hinweis.basiszins"))
        _frac_warn_col(fr, base_rate_data, "base_rate", hi=0.05)
    expected_days = (stopp_date - start_date) + 1
    fill_src = None
    if fr.nrow != expected_days:
        # seit 1.6.5: Hinweis nur bei Lücken über 5 Kalendertage (R .sim_prepare_data)
        dd0 = np.asarray(fr.get("date"), dtype=np.float64)
        dg = np.diff(dd0)
        big = np.flatnonzero(dg > 5)
        if big.size:
            k = int(big[int(np.argmax(dg[big]))])
            _message(chk_msg("a.locf_luecken", str(fr.nrow), str(int(expected_days)), str(big.size), str(int(dg[k])),
                             fmt_date(int(dd0[k]))))
        all_dates = np.arange(start_date, stopp_date + 1, dtype=np.int64)
        n = all_dates.size
        # Zeile je Kalendertag und Zahlenspalten mit LOCF seit 1.6.0 im Kern (sl_cal_index, sl_cal_fill_real)
        src = np.empty(n, dtype=np.int64)
        _ext.slc_cal_index(np.trunc(np.asarray(fr.get("date"), dtype=np.float64)), float(start_date), src)  # int(z)
        have = src >= 0
        new_cols, new_kinds = {"date": all_dates.astype(np.float64)}, {"date": "date"}
        names = ["date"] + [nm for nm in fr.names if nm != "date"]
        for nm in names[1:]:
            k = fr.kinds[nm]
            new_cols[nm], new_kinds[nm] = _fill_column(src, have, fr.cols[nm], k), k
        filled = np.ones(n, dtype=bool)
        filled[have] = np.asarray(pre_filled, dtype=bool)[src[have]]
        new_cols[".filled"], new_kinds[".filled"] = filled, "filled"
        names.append(".filled")
        fr.names, fr.cols, fr.kinds = names, new_cols, new_kinds
        fill_src = src
    elif np.any(pre_filled):
        fr.set(".filled", np.asarray(pre_filled, dtype=bool), "filled")
    # fill_src (seit 1.6.5): Quellzeile je Kalendertag bzw. None ohne Auffüllen (Studienkern)
    return {"data": fr, "start_date": start_date, "stopp_date": stopp_date, "fill_src": fill_src}


def _fill_column(src: np.ndarray, have: np.ndarray, v, k: str) -> np.ndarray:
    """Eine Spalte auf das Kalenderraster: Zahlen und Daten LOCF im Kern, sonst Wert der Quellzeile bzw. None
    (logisch: False); seit 1.6.5 eigene Funktion (auch für die getauschten Spalten des Studienkerns)."""
    n = src.size
    if k in ("numeric", "date", "posixct"):
        out = np.empty(n)
        _ext.slc_cal_fill_real(src, np.ascontiguousarray(v, dtype=np.float64), out, k == "numeric")
    else:
        out = np.empty(n, dtype=object)
        out[:] = None
        out[have] = v[src[have]]
        if k == "logical":
            out[np.equal(out, None)] = False
    return out


def _signal_col(fr: _Frame, col: str | None) -> np.ndarray | None:
    if col is None:
        return None   # keine Spalte: der Kern liest FALSE an jedem Tag (seit 1.6.1; bis 1.6.0 ein Feld aus False je Tag)
    v = fr.get(col)
    if fr.kinds[col] == "numeric":
        return np.array(v, dtype=np.float64)
    return np.array(v, dtype=object)


def _sim_build_state(fr: _Frame, strategy: dict, start_date: int, stopp_date: int,
                     sparer_pauschbetrag: float, use_sparer_pauschbetrag: bool, base_rate, base_rate_flex,
                     base_rate_data) -> dict:
    n = fr.nrow
    sim: dict = {
        "assets": {}, "status": {}, "market": {}, "trades": {}, "report": {},
        "totals": {
            "total_taxes": 0.0, "loss_capital_gains": 0.0, "loss_private_sales": 0.0,
            "private_sale_gains_ytd": 0.0, "private_sale_losses_ytd": 0.0,
            "sparer_pauschbetrag_annual": sparer_pauschbetrag,
            "sparer_pauschbetrag_remaining": sparer_pauschbetrag if use_sparer_pauschbetrag else 0.0,
            "sparer_pauschbetrag_used_total": 0.0, "current_year": year_of(start_date),
            "cgt_base_taxed_ytd": 0.0, "cgt_loss_added_ytd": 0.0, "cgt_loss_used_ytd": 0.0,
            "cgt_pool_start_ytd": 0.0,
        },
    }
    for name, a in strategy.items():
        ac = a.get("asset_class")
        deliverable = _is_true(a.get("deliverable"))
        regime = a.get("tax_regime")
        if regime is None:
            regime = {"etf": "investment_fund", "etn": "private_sale" if deliverable else "capital_gains",
                      "etc": "private_sale" if deliverable else "capital_gains", "certificate": "capital_gains",
                      "etn_standard": "capital_gains", "etn_deliverable": "private_sale"}.get(ac, "capital_gains")
        st_raw = a.get("start")
        bonus = a.get("partial_exemption")
        sim["assets"][name] = {
            "style": a.get("trading"),
            "start": start_date if st_raw is None else _date_or_fail(st_raw),
            "tax_regime": regime, "bonus": (0.0 if bonus is None else float(bonus)) / 100,
        }
        if a.get("trading") == "signal":
            sb, ss = a.get("signal_buy"), a.get("signal_sell")
            if sb is None or sb not in fr:
                _stop(chk_msg("a.m_sim_build_state", sb if sb is not None
                                                                                            else "NULL", name))
            if ss is None or ss not in fr:
                _stop(chk_msg("a.m_sim_build_state_2", ss if ss is not None
                                                                                             else "NULL", name))
            # seit 1.6.4 nur True/False oder 0/1 mit NA (bis 1.6.3 jeder Wert nach bool(), Text
            # "FALSE" als wahr, jede Zahl ungleich 0 als wahr)
            chk_col_signal(fr, sb, "simulation")
            chk_col_signal(fr, ss, "simulation")
        if base_rate_flex:
            if base_rate_data is None or base_rate_data not in fr:
                if base_rate_data is None:
                    _stop(chk_msg("a.m_sim_build_state_3"))
                _stop(chk_msg("a.m_sim_build_state_4", base_rate_data, base_rate_data, ", ".join(fr.names)))
            br = np.array(fr.get(base_rate_data), dtype=np.float64)
            br[np.isnan(br)] = 0.0
        else:
            br = np.full(n, float(base_rate) if base_rate is not None else 0.0)
        spread_a = a.get("spread")
        sim["market"][name] = {
            "base_rates": br,
            "asset_price": np.array(fr.get(name), dtype=np.float64),
            "signal_buy": _signal_col(fr, a.get("signal_buy")),
            "signal_sell": _signal_col(fr, a.get("signal_sell")),
            "spread_rate": (0.0 if spread_a is None else float(spread_a)) / 100,
        }
        sim["trades"][name] = {"raw": None}   # flache Felder des Kerns (_sim_engine_finish, seit 1.6.3)
    return sim   # status und report setzt der Kern (Startgewichte, Anfangszustand)


def _as_logical_col(fr: _Frame, col: str) -> np.ndarray:
    v = fr.get(col)
    k = fr.kinds[col]
    if k == "numeric":   # Schnellweg (seit 1.6.3): NA/NaN -> FALSE, sonst x != 0 wie die Schleife
        a = np.asarray(v, dtype=np.float64)
        return ~np.isnan(a) & (a != 0)
    if k == "logical" and all(x is True or x is False or x is None for x in v):
        return np.array([x is True for x in v], dtype=bool)
    out = np.zeros(len(v), dtype=bool)
    for i, x in enumerate(v):
        if _isna(x):
            continue
        if k == "numeric":
            out[i] = x != 0
        elif isinstance(x, str):
            out[i] = x in ("TRUE", "true", "T", "True")
        else:
            out[i] = bool(x)
    return out


def _sim_build_calendar(fr: _Frame, sim: dict, strategy: dict, start_date: int, stopp_date: int,
                        dca_mode, dca_span, dca_unit, dca_days, dca_value, dca_anchor, dca_start, dca_skip,
                        balance_mode, balance_span, balance_unit, balance_days, balance_anchor, balance_start,
                        balance_skip, event_col, event_mode, event_weight) -> dict:
    """Angaben der Termine und Tages-Flags (wie ``.sim_build_calendar`` in R): Kalender, Terminpläne
    (``_sched_spec``), Ereignis-Spalte und die Prüfungen; Termine, Splits, Flags, Aktivierung, Freibetrag und
    Startgewichte rechnet der Kern (core/slk_sim_prepare.h, Eingabe über ``_sim_engine_input``)."""
    flag_date = np.arange(start_date, stopp_date + 1, dtype=np.int64)
    n = flag_date.size
    if ".filled" in fr:
        flag_filled = np.asarray(fr.get(".filled"), dtype=bool).copy()
    else:
        flag_filled = np.zeros(n, dtype=bool)
    fr.drop(".filled")
    flag_assets = list(strategy.keys())
    for a, sd0, mode in (("dca", dca_start, dca_mode), ("balance", balance_start, balance_mode)):
        if not _is_true(mode) or sd0 is None:
            continue
        sd1 = _as_date(sd0)
        if sd1 is None:
            _stop(chk_msg("a.m_sim_build_calendar", a))   # seit 1.6.4 ohne Wert
        if sd1 > stopp_date:
            _stop(chk_msg("a.m_sim_build_calendar_2", "start von %s" % ("dca_plan()" if a == "dca" else "rebalance_plan()"), fmt_date(stopp_date)))
    balance = _sched_spec(balance_mode, balance_span, balance_unit, balance_days, flag_date, None, balance_anchor,
                         balance_start, balance_skip)
    dca = _sched_spec(dca_mode, dca_span, dca_unit, dca_days, flag_date, dca_value, dca_anchor, dca_start, dca_skip)
    event_mode = _match_arg(event_mode, ("additional", "replace"), "event_mode")
    flag_event = None
    if event_col is not None:
        if event_col not in fr:
            _stop(chk_msg("a.m_sim_build_calendar_3", event_col))
        # seit 1.6.5 wie Signalspalten: TRUE/FALSE oder 0/1, NA erlaubt
        chk_col_signal(fr, event_col, "simulation")
        flag_event = _as_logical_col(fr, event_col)
        if event_weight is not None:
            if not isinstance(event_weight, Mapping) or any(str(k) == "" for k in event_weight):
                _stop(chk_msg("a.m_sim_build_calendar_4"))
            event_weight = {str(k): v for k, v in event_weight.items()}
            unk = [k for k in event_weight if k not in strategy]
            if unk:
                _stop(chk_msg("m.sim_build_calendar", ", ".join(unk)))
            for nm, col in event_weight.items():
                if not isinstance(col, str) or col not in fr:
                    _stop(chk_msg("a.m_sim_build_calendar_5", ",".join(col) if isinstance(col, (list, tuple)) else str(col), nm))
                if not fr.is_numeric(col):
                    _stop(chk_msg("a.m_sim_build_calendar_6", col))
                wv = fr.get(col)[flag_event]
                if np.any(wv[~np.isnan(wv)] < 0):
                    _stop(chk_msg("a.m_sim_build_calendar_6", col))
            fehlt = [nm for nm in strategy if nm not in event_weight]
            if fehlt:
                _warn(chk_msg("a.m_sim_build_calendar_7", ", ".join(fehlt)))
    for name in flag_assets:
        st_a = sim["assets"][name]["start"]
        if st_a is not None and st_a > stopp_date:
            _stop(chk_msg("a.m_sim_build_calendar_8", name, fmt_date(stopp_date)))   # seit 1.6.4 ohne Eingabewert
    # bis 1.3.0 _sim_init_weights: mindestens ein Asset ab dem ersten Tag handelbar
    if not any(sim["assets"][nm]["start"] <= int(flag_date[0]) for nm in flag_assets):
        _stop(chk_msg("a.m_sim_build_calendar_9", fmt_date(int(flag_date[0]))))
    return {"data": fr,
            "flags": {"flag_date": flag_date, "flag_filled": flag_filled, "flag_assets": flag_assets, "dca": dca,
                      "balance": balance, "flag_event": flag_event, "event_replace": event_mode == "replace"},
            "event_weight": event_weight if event_col is not None else None}


# ═══════════════════════════════════════════════════════════════════════════

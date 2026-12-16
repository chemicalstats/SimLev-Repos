"""Fonds-Wrapper (Gegenstück zu ``r/R/wra_wrapper.R``): Anteilswert (NAV) aus einer inneren Strategie.

- ``wrapper_config(strategy, rebalance, costs, order_fee, volume)``  → :class:`SimLevWrapperConfig`
- ``wrapper_nav(data, wrapper, splits)``                             → :class:`SimLevWrapperNav`

Diese Datei enthält:
  _FundsCostsDefault()  Standard ``costs = funds_costs()`` (wird im Rumpf angelegt; Text wie in R).
  _FUNDS_COSTS
  _NavAttrs()
"""
from __future__ import annotations

import copy
import math
from typing import Any, Mapping

import numpy as np
import pandas as pd

from ._r.rformat import r_sprintf
from ._r.rlist import RList, _PrintFormat
from ._r.rnum import r_sum
from ._sim_base import _fee_spec, _filled_matrix, _message
from ._ipr_sim_base import _to_frame
from ._sim_blocks import (
    SimLevFundsCosts, SimLevRebalancePlan, SimLevSplitRule, _blk_print, _fee_text, _one_num, _sched_text, funds_costs
)
from ._sim_config import _fmt15 as _fmt
from ._sim_config import Strategy, _is_wrapper, _strategy_wrappers, create_strategy, strategy_validate
from ._sim_config import _wrapper_assets_text
from ._gnu_data_prep import _to_date
from ._ipr_pruefen import chk_is_factor, chk_msg, chk_scalar, chk_stop

__all__ = ["wrapper_config", "wrapper_nav", "SimLevWrapperConfig", "SimLevWrapperNav"]


# ── wrapper_config ───────────────────────────────────────────────────────────

class SimLevWrapperConfig(RList, _PrintFormat):
    """Fonds-Wrapper (R: ``wrapper_config()``): Felder ``strategy``, ``rebalance``, ``costs``, ``order_fee``,
    ``volume``; ``print()`` wie ``print.SimLevWrapperConfig``."""
    r_class = ("SimLevWrapperConfig",)

    def format(self) -> str:
        rb = self["rebalance"]
        if rb is None:
            umsch = "keines"
        elif rb["event_col"] is not None and rb["event_mode"] == "replace":
            umsch = "an Ereignissen (Spalte '%s')" % rb["event_col"]
        else:
            umsch = _sched_text(rb["span"], rb["unit"], rb["days"], rb["anchor"])
        vol = self["volume"]
        return _blk_print("Fonds-Wrapper (wrapper_config)",
                          [("Innere Assets", _wrapper_assets_text(self["strategy"])),
                           ("Umschichten", umsch),
                           ("Fondskosten", "%s %% p. a. (täglich je Kalendertag)" % _fmt(self["costs"]["fee"])),
                           ("Performancegebühr", "%s %% über dem Höchststand (täglich abgegrenzt, jährlich "
                            "festgeschrieben)" % _fmt(self["costs"]["performance_fee"])),
                           ("Ordergebühr innen", _fee_text(self["order_fee"])),
                           ("Fondsvolumen", "nicht angegeben (Start mit 100)" if vol is None
                            else r_sprintf("%.2f EUR", vol))])


class _FundsCostsDefault:
    """Standard ``costs = funds_costs()`` (wird im Rumpf angelegt; Text wie in R)."""

    __slots__ = ()

    def __repr__(self) -> str:
        return "funds_costs()"


_FUNDS_COSTS = _FundsCostsDefault()


def wrapper_config(strategy: Any, *, rebalance: Any = None, costs: Any = _FUNDS_COSTS, order_fee: Any = None,
                   volume: Any = None) -> SimLevWrapperConfig:
    """Fonds-Wrapper konfigurieren.

    Beschreibt einen Fonds-Wrapper: Innen handelt eine eigene Strategie (mit Umschichten, Signalen und
    Ordergebühren), es fallen Verwaltungs- und Performancegebühr an. Außen ist der Wrapper **ein** Asset der
    Strategie: ``asset_config(..., wrapper = wrapper_config(...))``. Der Anleger kauft und verkauft Anteile mit
    eigenem Spread und eigenen Order- und Sparplangebühren und zahlt Steuern wie auf ein Einzelpapier (nach
    ``asset_class`` bzw. ``tax_regime``). ``simulation`` rechnet dafür je Lauf den Anteilswert mit
    ``wrapper_nav``.

    Args:
        strategy: Innere Strategie: Objekt aus ``create_strategy`` oder eine benannte Liste, die
            ``create_strategy(assets = )`` annimmt. Die Namen sind Kursspalten in ``data``. Kein inneres Asset
            darf selbst einen Wrapper haben (Fehler). Innere Signale (``trading = "signal"``) sind erlaubt und
            beziehen sich auf Spalten in ``data``. Die Gewichte (``share``) müssen sich auf 1 summieren. Innere
            Spreads gelten wie angegeben (Standard 0); Werte > 0 ergeben beim Erzeugen einen Hinweis mit der Liste
            der Assets.
        rebalance: ``None`` (kein Umschichten) oder ein Objekt aus ``rebalance_plan``: Umschichten innerhalb des
            Wrappers.
        costs: Objekt aus ``funds_costs``: Verwaltungsgebühr ``fee`` in Prozent p. a. und Performancegebühr
            ``performance_fee`` in Prozent (Rechnung siehe ``wrapper_nav``). Standard: ``funds_costs()`` (0,95 %
            p. a., 5 %).
            Die Standardwerte entsprechen den Gebühren eines wikifolio-Zertifikats: Zertifikategebühr 0,95 % p. a. und
            eine Performancegebühr auf neue Höchststände (dort 5 bis 30 %, hier das untere Ende). Für Fonds ohne
            Performancegebühr ``funds_costs(performance_fee = 0)`` angeben.
        order_fee: Ordergebühr der inneren Käufe und Verkäufe (beim Start und beim Umschichten), im Format von
            ``sim_costs``: Zahl (EUR je Order) oder ``{"fixed": ..., "percent": ..., "min": ..., "max": ...}``.
            ``None`` = keine.
        volume: ``None`` oder Fondsvolumen in EUR (eine Zahl > 0). Pflicht, sobald ``order_fee`` feste Beträge
            enthält (``fixed`` oder ``min`` > 0 bzw. ``max`` < ∞), sonst Fehler; reine Prozentgebühren gehen ohne
            ``volume``. Die innere Rechnung startet mit ``volume``, ohne Angabe mit 100. Einzahlungen der Anleger
            ändern das Fondsvolumen nicht.

    Returns:
        Objekt der Klasse ``SimLevWrapperConfig``: Liste mit ``strategy`` (geprüft, Klasse ``strategy``),
        ``rebalance``, ``costs``, ``order_fee`` (wie übergeben) und ``volume``. ``print`` zeigt innere Assets,
        Umschichten, Kosten, Ordergebühr und Volumen und liefert ``x`` unsichtbar zurück.

    Details:
        **Steuerliche Einordnung.** Ob ein konkreter Wrapper steuerlich ein Investmentfonds (``tax_regime =
        "investment_fund"`` mit ``partial_exemption``, Vorabpauschale) oder eine Kapitalforderung ist
        (``asset_class = "certificate"``: Besteuerung erst beim Verkauf, ohne Vorabpauschale und
        Teilfreistellung), entscheidet der Nutzer über ``asset_class``/``tax_regime`` des äußeren Assets; der Code
        legt das nicht fest.

        **Performancegebühr.** Die Rechnung folgt den Leitlinien der ESMA zu Performancegebühren (tägliche
        Abgrenzung bei jeder Berechnung des Anteilswerts, Festschreibung höchstens einmal jährlich,
        High-Water-Mark über die ganze Laufzeit). Diese Leitlinien gelten für OGAW. Bei Zertifikaten gelten die
        Emissionsbedingungen des Produkts; der Nutzer prüft, ob die Rechnung dazu passt.

        **Kleines Volumen.** Mindestbeträge der Engine (z. B. entfallen Umschichtungen unter 0,01 EUR) beziehen
        sich innen auf das Volumen (ohne ``volume`` 100). Für eine genaue Übereinstimmung mit der direkt
        gehaltenen Strategie ``volume`` in der Größe des Depots angeben.

        Mit Wrapper-Assets sind keine äußeren Signale möglich (``trading = "bnh"``).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["Welt"] = 100 * np.cumprod(1 + rng.normal(1e-3, 0.01, n))   # Gewinn über dem Sparer-Pauschbetrag
        d["Gold"] = 50 * np.cumprod(1 + rng.normal(1e-4, 0.008, n))
        w = simlev.wrapper_config(simlev.create_strategy(Welt=simlev.asset_config(asset_class="etf", share=0.7),
                                                        Gold=simlev.asset_config(asset_class="etc", share=0.3)),
                                  rebalance=simlev.rebalance_plan(unit="quarter"),
                                  costs=simlev.funds_costs(fee=0.95, performance_fee=10))
        s = simlev.create_strategy(Zertifikat=simlev.asset_config(asset_class="certificate", spread=0.5, wrapper=w))
        r = simlev.simulation(d, s, start_value=100000, tax=simlev.tax_profile(church_tax=8), liquidate=True)
        print(r["tax_report"]["total_taxes_paid"])
    """
    if isinstance(costs, _FundsCostsDefault):
        costs = funds_costs()
    if strategy is None:
        chk_stop("a.m_wrapper_config")
    if not isinstance(strategy, Strategy):
        if not isinstance(strategy, (Mapping, list, tuple)):   # seit 1.6.4 ohne Klasse
            chk_stop("a.m_wrapper_config_2")
        strategy = create_strategy(assets=strategy)
    strategy_validate(strategy)
    nested = _strategy_wrappers(strategy)
    if nested:
        raise ValueError(chk_msg("a.m_wrapper_config_3", nested[0]))
    total = r_sum(np.array([float(a["share"]) for a in strategy.values()], dtype=np.float64))
    if abs(total - 1) > 1e-6:
        raise ValueError(chk_msg("m.wrapper_config", total))
    if rebalance is not None and not isinstance(rebalance, SimLevRebalancePlan):
        chk_stop("a.m_wrapper_config_4")
    if not isinstance(costs, SimLevFundsCosts):
        raise ValueError(chk_msg("a.m_wrapper_config_5"))
    from ._sim_blocks import _fee_norm
    order_fee = _fee_norm(order_fee)
    fs = _fee_spec(order_fee, "wrapper_config", "order_fee")
    volume = chk_scalar(volume)   # Länge 1 wie Einzelwert
    if volume is not None and (not _one_num(volume) or volume <= 0):
        chk_stop("a.m_wrapper_config_6")
    if fs is not None and volume is None and (fs["fixed"] > 0 or fs["min"] > 0 or math.isfinite(fs["max"])):
        chk_stop("a.m_wrapper_config_7")
    spr = [(nm, 0.0 if a.get("spread") is None else float(a["spread"])) for nm, a in strategy.items()]
    if any(v > 0 for _, v in spr):
        _message("Hinweis: wrapper_config: innere Assets mit Spread > 0: %s; der Spread gilt in der inneren "
                 "Rechnung (Kauf und Umschichten)." % ", ".join("'%s' (%s %%)" % (nm, _fmt(v)) for nm, v in spr if v > 0))
    out = SimLevWrapperConfig()
    for k, v in (("strategy", strategy), ("rebalance", rebalance), ("costs", costs), ("order_fee", order_fee),
                 ("volume", None if volume is None else float(volume))):
        out[k] = v
    return out


# ── Anteilswert ──────────────────────────────────────────────────────────────

class _NavAttrs(dict):
    """``attrs`` eines :class:`SimLevWrapperNav` (``inner``, ``wrapper``). pandas gibt ``attrs`` bei jeder Auswahl
    (Zeilen, Spalten, ``head``, ``query``, ``copy`` …) per ``copy.deepcopy`` an das Ergebnis weiter; hier ergibt
    das ein leeres ``dict``: Eine Auswahl ist eine gewöhnliche Tabelle ohne Attribute (R: ``[.SimLevWrapperNav``,
    seit 0.10.0), und das innere Ergebnis wird nicht mehr bei jeder Spaltenauswahl tief kopiert."""

    __slots__ = ()

    def __deepcopy__(self, memo) -> dict:
        return {}


class SimLevWrapperNav(pd.DataFrame):
    """Anteilswert eines Fonds-Wrappers (R-Klasse ``c("SimLevWrapperNav", "data.frame")``): Spalten ``date``,
    ``nav``, ``gross``, ``fee``, ``perf_fee``, ``perf_paid``, ``hwm``; ``attrs["inner"]`` (inneres
    :class:`simlev.SimLevResult`) und ``attrs["wrapper"]`` (:class:`SimLevWrapperConfig`). Jede Auswahl (Zeilen,
    Spalten, ``head()``, ``query()``, ``loc``/``iloc``) ist ein gewöhnlicher ``pandas.DataFrame`` (bzw. eine
    ``Series``) ohne ``attrs`` (R: ``[.SimLevWrapperNav`` liefert einen data.frame ohne Klasse und Attribute;
    Julia: ``rows()`` ohne Klasse und Attribute)."""

    r_class = ("SimLevWrapperNav", "data.frame")

    @property
    def _constructor(self):
        return pd.DataFrame

    def copy(self, deep=True):
        """Kopie mit Klasse und ``attrs`` (seit 1.6.5; R: ``y <- x`` behält Klasse und Attribute; bis 1.6.4
        lieferte ``copy()`` einen gewöhnlichen ``DataFrame``). Auswahlen bleiben gewöhnliche ``DataFrame`` (wie R)."""
        out = SimLevWrapperNav(pd.DataFrame(self).copy(deep=deep))
        out.attrs = dict(self.attrs)
        return out

    def __copy__(self):
        return self.copy(deep=False)

    def __deepcopy__(self, memo=None):
        out = self.copy(deep=True)
        out.attrs = copy.deepcopy(dict(self.attrs), memo)
        return out

    @property
    def attrs(self) -> dict:
        """``attrs`` als :class:`_NavAttrs` (auch nach ``pickle``, das ``attrs`` als ``dict`` zurückgibt)."""
        a = self._attrs
        if type(a) is not _NavAttrs:
            a = _NavAttrs(a)
            object.__setattr__(self, "_attrs", a)
        return a

    @attrs.setter
    def attrs(self, value) -> None:
        object.__setattr__(self, "_attrs", _NavAttrs(value))

    def format(self) -> str:
        w = self.attrs.get("wrapper")
        if not _is_wrapper(w) or not len(self) or not all(c in self.columns for c in ("date", "nav", "gross")):
            # seit 1.6.5: print_data_frame gibt den Text zurück (bis 1.6.4 umgeleitet, die Ausgabe blieb leer)
            from ._r.fmt import print_data_frame
            return print_data_frame(pd.DataFrame(self)).rstrip("\n")
        n = len(self)
        dates = np.asarray(self["date"]).astype("datetime64[D]")
        nav = np.asarray(self["nav"], dtype=np.float64)
        gross = np.asarray(self["gross"], dtype=np.float64)
        return _blk_print("Anteilswert (wrapper_nav)",
                          [("Zeitraum", "%s bis %s (%d %s)" % (str(dates[0]), str(dates[n - 1]), n,
                                                              "Datentag" if n == 1 else "Datentage")),
                           ("Fondskosten", "%s %% p. a." % _fmt(w["costs"]["fee"])),
                           ("Performancegebühr", "%s %% über dem Höchststand" % _fmt(w["costs"]["performance_fee"])),
                           ("Endwert", r_sprintf("%.4f (brutto %.4f, Start 100)", float(nav[n - 1]),
                                                 float(gross[n - 1])))])

    def __repr__(self) -> str:
        return self.format()

    __str__ = __repr__

    def _repr_html_(self):  # pragma: no cover - Jupyter
        return "<pre>%s</pre>" % self.format()


def wrapper_nav(data: Any, wrapper: Any, *, splits: Any = None) -> SimLevWrapperNav:
    """Anteilswert eines Fonds-Wrappers.

    Rechnet den täglichen Anteilswert eines Wrappers aus ``wrapper_config``: innere Bruttorechnung mit
    ``simulation``, dann Verwaltungsgebühr je Kalendertag und Performancegebühr gegen die High-Water-Mark.
    ``simulation()`` verwendet dieselbe Rechnung für Wrapper-Assets; ``wrapper_nav()`` dient für eigene
    Auswertungen und Grafiken, als Renditequelle für ``withdrawal_simulation`` (``x = wrapper_nav(...)``) und zur
    Prüfung.

    Args:
        data: ``pandas.DataFrame`` (nur Tabelle) mit Spalte ``date`` und den Kursspalten (und ggf. Signal- und Ereignisspalten) der
            inneren Strategie. ``date`` wird wie in ``simulation()`` als Datum gelesen; unsortierte Zeilen werden
            nach Datum sortiert.
        wrapper: Objekt aus ``wrapper_config``.
        splits: ``None`` oder Objekt aus ``split_rule`` für die inneren Spalten (in ``simulation()`` die
            ``splits`` des Aufrufs).

    Returns:
        Objekt der Klasse ``["SimLevWrapperNav", "data.frame"]`` mit einer Zeile je NAV-Tag:

        - date: Datum.
        - nav: Anteilswert NAV_t (Start 100).
        - groß: Bruttowert 100 · G_t / G_0 ohne Fondskosten.
        - fee: Verwaltungsgebühr des Tages je Anteil f_t.
        - perf_fee: Abgegrenzte (aufgelaufene, noch nicht festgeschriebene) Performancegebühr je Anteil A_t am Tag
          t.
        - perf_paid: Am Tag festgeschriebene Performancegebühr je Anteil (am letzten NAV-Tag eines Kalenderjahres
          A_t, sonst 0).
        - hwm: High-Water-Mark H nach dem Tag (nach einer Festschreibung).

        Attribute: ``inner`` (das innere ``SimLevResult``) und ``wrapper`` (das ``SimLevWrapperConfig``).
        ``print`` zeigt Zeitraum, Kosten p. a. und Endwert (mit Brutto) und liefert ``x`` unsichtbar zurück.

        **Auswahl.** Jede Auswahl von Zeilen oder Spalten (``x[i, ]``, ``x[j]``, ``x[i, j]``, ``x[]``, ``head()``,
        ``tail()``, ``subset()``) liefert einen gewöhnlichen ``data.frame`` ohne Klasse ``SimLevWrapperNav`` und
        ohne die Attribute ``inner`` und ``wrapper``, weil das innere Ergebnis nicht mehr zum Ausschnitt passt
        (Python: ``pandas.DataFrame`` ohne ``attrs``, Julia: ``rows()`` ohne Klasse und Attribute). Für
        ``withdrawal_simulation`` ist ein Ausschnitt keine Renditequelle mehr:
        ``withdrawal_simulation(withdrawal_cohorts(x[i, ], price = "nav", inflation = 2))``.

    Details:
        **1. Innere Bruttorechnung.** ``simulation(d, strategy, start_value = S, costs = sim_costs(order_fee =
        order_fee), rebalance = rebalance, splits = splits, tax = None, fractions = True)`` mit S = ``volume``,
        ohne ``volume`` S = 100. ``d`` ist ``data`` ab der ersten Zeile, in der mindestens eine innere Kursspalte
        einen Wert hat. NAV-Tage sind die Zeilen von ``d``, die die innere Rechnung nicht als aufgefüllt führt; an
        Tagen, an denen alle inneren Kurse ``NA`` sind (oder die das Attribut ``filled`` als aufgefüllt
        kennzeichnet), gibt es keinen Anteilswert. G_t ist der Gesamtwert der inneren Rechnung am NAV-Tag t; vor
        dem ersten NAV-Tag gilt G_0 = S. Der Paketzustand der Ordergebühren wird gesichert und, auch bei Fehlern,
        wiederhergestellt.

        **2. Verwaltungsgebühr täglich je Kalendertag.** Mit U_0 = 100: a_t = U_t-1 · G_t / G_t-1, f_t = a_t ·
        (fee / 100 · Δ d_t / D_t), U_t = a_t - f_t. Δ d_t = Kalendertage seit dem vorigen NAV-Tag (am ersten
        NAV-Tag seit dem ersten Tag von ``d``, in der Regel 0), D_t = 366 im Schaltjahr des Datums t, sonst 365.
        Ein Zeitraum über den Jahreswechsel zählt mit D_t des Jahres von t. Rechenfolge: ((fee / 100) · Δ d_t) /
        D_t, dann mal a_t.

        **3. Performancegebühr (High-Water-Mark über die ganze Laufzeit).** Mit H = 100: A_t = pf / 100 * max(0,
        U_t - H), NAV_t = U_t - A_t mit pf = ``performance_fee``. Am letzten NAV-Tag jedes Kalenderjahres wird
        festgeschrieben: U_t := NAV_t, danach H := max(H, U_t). Am letzten NAV-Tag insgesamt wird nicht
        festgeschrieben; die Abgrenzung steckt bereits im Anteilswert. Die Verwaltungsgebühr bemisst sich an U
        (vor der Abgrenzung).

        **Näherungen.** Die Kosten werden auf die Bruttorechnung angewandt; feste Ordergebühren beziehen sich
        damit auf das Volumen ohne abgezogene Fondskosten. Einzahlungen der Anleger ändern das Fondsvolumen nicht.
        Eine Ordergebühr beim Start und ein innerer Spread senken schon den ersten Anteilswert (100 · G_1 / S).

        **Randfälle.** Ein einziger Datentag ergibt einen Anteilswert ohne Gebühr (die innere Rechnung warnt dann
        wie ``simulation()`` vor nicht definierten Kennzahlen). Sind alle inneren Kurse ``NA``, fehlt eine innere
        Spalte oder ist G_t-1 ≤ 0 bzw. G_t nicht endlich und positiv, folgt ein Fehler. Meldungen der inneren
        Rechnung erscheinen als „Hinweis: wrapper_nav (innere Rechnung): ...“, Warnungen und Fehler als
        „wrapper_nav (innere Rechnung): ...“. Rechtliche Einordnung der Performancegebühr: siehe
        ``wrapper_config``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["Welt"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["Gold"] = 50 * np.cumprod(1 + rng.normal(1e-4, 0.008, n))
        w = simlev.wrapper_config(simlev.create_strategy(Welt=simlev.asset_config(asset_class="etf", share=0.7),
                                                        Gold=simlev.asset_config(asset_class="etc", share=0.3)),
                                  costs=simlev.funds_costs(fee=0.95, performance_fee=10))
        nv = simlev.wrapper_nav(d, w)
        print(nv["nav"].iloc[-1] / nv["gross"].iloc[-1] - 1)   # Kosten über die Laufzeit
    """
    # seit 1.6.4 Meldungen ohne Klasse; data nur als Tabelle, die Meldung nennt die Umwandlung
    # (wie simulation())
    if not _is_wrapper(wrapper):
        chk_stop("a.m_wrapper_nav")
    if splits is not None and not isinstance(splits, SimLevSplitRule):
        chk_stop("a.m_wrapper_nav_2")
    if not isinstance(data, pd.DataFrame) or "date" not in [str(c) for c in data.columns]:
        chk_stop("e1.tabelle_spalten", "wrapper_nav", chk_msg("tabelle.formen"))
    fa = data.attrs.get("filled")
    if chk_is_factor(data["date"]):   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
        chk_stop("spalte_faktor", "wrapper_nav", "date")
    data = pd.DataFrame(data).copy()
    data["date"] = _to_date(data["date"], "wrapper_nav: data$date")
    days = np.asarray(data["date"]).astype("datetime64[D]")
    na = np.isnat(days)
    if na.any():
        raise ValueError(chk_msg("m.wrapper_nav", int(np.flatnonzero(na)[0]) + 1))
    zd = days.astype(np.int64)
    fr_filled = fa
    if np.any(np.diff(zd) < 0):                  # nach Datum sortieren (wie simulation())
        o = np.argsort(zd, kind="stable")
        data = data.iloc[o].reset_index(drop=True)
        fa_m, fa_cols, fa_n = _filled_matrix(fa)
        fr_filled = None
        if fa_m is not None and fa_n == len(o):
            fr_filled = pd.DataFrame(fa_m[o, :], columns=fa_cols) if fa_cols is not None else fa_m[o, :]
    data.attrs = {}
    fr = _to_frame(data)
    fr.filled_attr = fr_filled
    return _wrapper_nav_calc(fr, wrapper, splits, tag="wrapper_nav", who="wrapper_nav")


# R rechnet mit NA (signalisierendes NaN) ohne Gleitkomma-Warnungen
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["wrapper_config", "wrapper_nav", "SimLevWrapperConfig", "SimLevWrapperNav"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sim_wrapper import _wrapper_nav_calc  # noqa: E402


# Registrierung an der Engine: ``_sim_wrapper._wrapper_nav_calc`` erzeugt Objekte dieser Klassen
from . import _sim_wrapper as _sim_wrapper_mod  # noqa: E402

_sim_wrapper_mod.SimLevWrapperConfig = SimLevWrapperConfig
_sim_wrapper_mod._NavAttrs = _NavAttrs
_sim_wrapper_mod.SimLevWrapperNav = SimLevWrapperNav

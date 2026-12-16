"""Bausteine für ``simulation()`` (Gegenstück zu ``r/R/pla_sim_blocks.R``).

- ``dca_plan(value, span, days, unit, anchor, start, skip, fill_deficits, drawdown)``   → ``dca``

Diese Datei enthält:
  SimLevDcaPlan()  Sparplan (R: ``dca_plan()``).
"""
from __future__ import annotations

from typing import Any


from ._r.rlist import RList
from ._sim_base import _stop
from ._ipr_pruefen import _match_arg  # format(x, digits = 15), R: .blk_fmt (seit 1.6.4 eine Fassung)
from ._sim_config import _fmt15 as _fmt  # format(x, digits = 15), R: .blk_fmt (seit 1.6.4 eine Fassung)
from ._grx_util import _MISSING
from ._grx_util import _Missing
from ._ipr_pruefen import chk_msg   # seit 1.6.5
from ._ipr_pruefen import chk_int1, chk_scalar

__all__ = ["dca_plan", "SimLevDcaPlan"]

from ._sim_blocks import _blk_doc


class SimLevDcaPlan(RList):
    """Sparplan (R: ``dca_plan()``)."""
    r_class = ("SimLevDcaPlan",)

    def format(self) -> str:
        return _blk_print("Sparplan (dca_plan)",
                          [("Betrag", "%s EUR je Termin" % _fmt(self["value"])),
                           ("Termine", _sched_text(self["span"], self["unit"], self["days"], self["anchor"])),
                           ("Bezugsdatum", _start_text(self["start"])),
                           ("Erster Simulationstag", "ausgelassen" if self["skip"] is True else "mit Termin"),
                           ("Verteilung", "zuerst Wert-Defizite auffüllen, Rest nach Strategie-Gewichten"
                            if self["fill_deficits"] is True else "nach Strategie-Gewichten")]
                          # seit 1.7.0: nur, wenn nicht der Standard (zeitgewichteter Wertindex)
                          + ([("Drawdowns", "auf dem Depotwert (mit Einzahlungen)")]
                             if self.get("drawdown") == "worth" else []))


@_blk_doc
def dca_plan(value: Any = _MISSING, span: Any = _MISSING, days: Any = None, *,
             unit: Any = ("month", "quarter", "year"), anchor: Any = ("start", "end"), start: Any = None,
             skip: Any = False, fill_deficits: Any = False, drawdown: Any = ("twr_index", "worth")) -> SimLevDcaPlan:
    """Baustein für simulation (gemeinsamer Text in ``_BLK_DOC_KOPF`` und ``_BLK_DOC_SCHLUSS``).
    Args:
        value: ``dca_plan``: Betrag je Sparplan-Termin in EUR; Pflicht, eine einzelne endliche Zahl ``> 0``
            (Vektor, ``NA`` oder Text: Fehler).
        span: ``dca_plan``: Abstand zwischen zwei Terminen in Perioden von ``unit`` (z. B. ``3`` mit ``"month"`` =
            alle drei Monate); Pflicht, eine einzelne ganze Zahl ``>= 1`` (sonst Fehler). ``rebalance_plan``:
            Rebalancing-Intervall in Perioden von ``unit``; ``None`` (Standard) = 1, sonst eine einzelne endliche
            Zahl ``>= 1`` (seit 1.6.4 eine ganze Zahl; vorher lief z. B. 1.5 wie 1), höchstens 2147483647 (bei ``"quarter"`` 715827882).
        days: Integer-Vektor (keine Matrix, mindestens ein Tag) oder ``None``. Tag(e) innerhalb jeder Periode (1--31): bei ``"month"`` Tag des
            Monats, bei ``"quarter"`` Tag im ersten Monat der Periode, bei ``"year"`` Tag im Januar; mit ``anchor
            = "end"`` rückwärts vom Periodenende gezählt (1 = letzter Tag). Nicht existierende Tage entfallen (z.
            B. Tag 31 im April, bei ``"end"`` Tag 31 vom Ende im Februar). Werte außerhalb von 1--31 oder nicht
            ganzzahlig: Fehler; doppelte Tage ergeben nur einen Termin (Warnung, der Baustein enthält jeden Tag
            einmal). Fallen bei Handelstagsdaten mehrere Sparplantermine auf denselben Handelstag (Verschiebung
            von Wochenenden), wird je Termin eine Rate eingezahlt. ``None`` (Standard) = erster Tag der Periode.
        unit: Einheit des Abstands: ``"month"`` (Standard), ``"quarter"`` oder ``"year"``. Perioden beginnen am
            Monatsersten des Startmonats (``start`` bzw. erster Datentag), bei ``"year"`` am 1. Januar; Quartale
            sind daher nicht zwingend Kalenderquartale.
        anchor: Bezugspunkt für ``days``: ``"start"`` (Standard, ab Periodenbeginn) oder ``"end"`` (ab
            Periodenende). Ohne ``days`` wirkungslos.
        start: Date, Zeitpunkt oder ``"JJJJ-MM-TT"`` (keine Zahl) oder ``None``. Bezugsdatum des Terminplans: Die Perioden beginnen am
            Monatsersten dieses Datums (bei ``"year"`` am 1. Januar); Termine vor dem ersten Datentag entfallen.
            Kein Datum: Fehler beim Anlegen; liegt das Datum nach dem letzten Datentag, bricht ``simulation()``
            mit Fehler ab. ``None`` (Standard) = erster Tag von ``data``.
        skip: Logisch. ``dca_plan``: Sparplan-Termin am ersten Simulationstag auslassen (Termine an anderen Tagen
            bleiben). ``rebalance_plan``: Rebalancing-Termin am ersten Simulationstag auslassen. Mit ``event_col``
            und ``event_mode = "replace"`` (Rebalancing nur an Ereignistagen) heißt ``skip = True``: am ersten Tag
            nicht umschichten, das Startkapital wird wie ohne Rebalancing angelegt; mit ``skip = False`` wird am
            ersten Tag (und am Starttag später startender Assets) über das Rebalancing nach Zielgewichten gekauft.
            Standard: ``False``.
        fill_deficits: ``dca_plan``: ``False`` (Standard): Jede Rate wird fix nach den **Strategie-Gewichten**
            (``share``) verteilt, renormiert über die aktiven Assets — 70:30 bleibt 70:30, unabhängig von der
            Depot-Drift. ``True``: Die Rate wirkt als Mini-Rebalancing — sie füllt zuerst die Wert-Defizite zu den
            Strategie-Zielen; ein Rest wird nach Strategie-Gewichten verteilt.
        drawdown: ``dca_plan``: Grundlage der Drawdowns (und von ``max_drawdown``, Ulcer, Calmar, Martin, Serenity)
            mit Sparplan: ``"twr_index"`` (Standard) = zeitgewichteter Wertindex (Einzahlungen heben keinen
            Verlust auf, die Rendite dazu ist ``ttwror``) oder ``"worth"`` = Depotwert mit Einzahlungen (die
            Rendite dazu ist ``cagr``). Ohne Sparplan gilt immer der Depotwert. Seit 1.7.0; bis 1.6.6 hing die
            Grundlage vom ersten Zufluss in den Daten ab.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["A"] = 100 * 1.0003 ** np.arange(n)
        r = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class="etf")),
                              dca=simlev.dca_plan(100, 1))
        print(r["worth"][-1], r["invested"][-1])
    """
    who = "dca_plan"
    value = None if isinstance(value, _Missing) else chk_scalar(value)   # Länge 1 wie Einzelwert
    span = None if isinstance(span, _Missing) else chk_scalar(span)
    unit, anchor, start, skip, fill_deficits, drawdown = (chk_scalar(v) for v in (unit, anchor, start, skip,
                                                                                   fill_deficits, drawdown))
    if not _one_num(value) or value <= 0:
        _stop(chk_msg("a.m_one", who))
    days = _blk_days(who, days)
    unit = _match_arg(unit, ("month", "quarter", "year"), "unit", fn="dca_plan")
    anchor = _match_arg(anchor, ("start", "end"), "anchor", fn="dca_plan")
    # seit 1.6.4 Obergrenze; eine Meldung (ganz_bis) statt zweier Formen
    chk_int1(span, who, "span", lo=1, hi=_blk_span_max(unit))
    _blk_start(who, start)
    _blk_lgl(who, skip, "skip")
    _blk_lgl(who, fill_deficits, "fill_deficits")
    # seit 1.7.0: Grundlage der Drawdowns; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
    drawdown = _match_arg(drawdown, ("twr_index", "worth"), "drawdown", fn="dca_plan")
    return _mk(SimLevDcaPlan, [("value", value), ("span", span), ("days", days), ("unit", unit), ("anchor", anchor),
                               ("start", start), ("skip", bool(skip)), ("fill_deficits", bool(fill_deficits))]
               + ([("drawdown", drawdown)] if drawdown != "twr_index" else []))


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["dca_plan", "SimLevDcaPlan"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._sim_blocks import (  # noqa: E402
    _one_num, _blk_lgl, _blk_days, _blk_start, _blk_span_max, _blk_print, _sched_text, _start_text, _mk
)


# Registrierung an der Engine: ``_sim_blocks`` prüft den Baustein ``dca`` gegen diese Klasse
from . import _sim_blocks as _sim_blocks_mod  # noqa: E402

_sim_blocks_mod.SimLevDcaPlan = SimLevDcaPlan

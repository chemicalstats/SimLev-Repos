"""Ergebnisobjekt der Simulation (R-Klasse ``SimLevResult``) mit ``print`` und ``summary``."""
from __future__ import annotations

from typing import Any

import numpy as np

from ._r.rlist import RList, _PrintFormat
from ._r.rformat import r_sprintf
from ._r.rnum import NA_REAL
from ._sim_base import _eng_rv
from ._sim_util import _n_tage
from ._por_util import _na
from ._ipr_pruefen import chk_msg   # seit 1.6.5

__all__ = ["SimLevResult", "SimLevSummary"]

_LINE = "═" * 62
_RULE = "  " + "─" * 21


def _undef_text(um: Any, metric: str) -> str:
    """``.undef_text()``: "nicht definiert (<Ursache>)" aus ``undefined_metrics``."""
    d = None
    try:
        if um is not None and len(um) and metric in list(um["metric"]):
            d = list(um["detail"])[list(um["metric"]).index(metric)]
    except (KeyError, TypeError):
        d = None
    return "nicht definiert" if d is None else "nicht definiert (%s)" % d


class SimLevResult(RList, _PrintFormat):
    """Ergebnis von :func:`simlev.simulation` (R-Klasse ``SimLevResult``).

    Geordnetes ``dict`` mit Attributzugriff (``res["worth"]`` und ``res.worth``). Elemente in
    der Reihenfolge wie in R: ``dates`` (``datetime64[D]``), ``filled``, ``worth``,
    ``twr_index``, ``invested``, ``external_flows``, ``cagr``, ``ttwror``, ``drawdowns``,
    ``statistics`` (``dict``), ``buys``/``sells`` (``pandas.Series`` je Asset), ``report``
    (``dict`` je Asset mit den Tagesvektoren ``worth``, ``money``, ``flows``, ``total``,
    ``share``), ``tax_report`` (``dict``; ``tariff_years`` als ``pandas.DataFrame``,
    ``next_year`` als ``dict``), ``undefined_metrics`` (``pandas.DataFrame`` mit ``metric``,
    ``reason``, ``detail``), ``open_lots`` (``dict`` je Asset oder ``None``) sowie ggf.
    ``fees_paid`` und ``harvest_days``. Zusätzlich (nur Python) liefert ``trades`` die Lots,
    Verkäufe, Steuer- und Gebührenbuchungen je Asset.
    """

    r_class = ("SimLevResult",)

    @property
    def trades(self) -> dict:
        t = getattr(self, "_trades", {})
        if t and not isinstance(next(iter(t.values())), dict):   # flache Felder des Kerns (seit 1.6.3): einmal umbauen
            from ._sim_engine import _trades_dicts
            t = {nm: _trades_dicts(raw) for nm, raw in t.items()}
            object.__setattr__(self, "_trades", t)
        return t

    # ── Druckausgabe (print.SimLevResult) ────────────────────────────────
    def format(self) -> str:
        s = self["statistics"]
        um = self.get("undefined_metrics")
        ext = bool(self.get("external_flows"))
        out = ["", _LINE, "                 SimLev Simulationsergebnisse                 ", _LINE, ""]
        out += ["  Wertentwicklung", _RULE]

        def pct(v, metric, suffix=""):
            return _undef_text(um, metric) if _na(v) else r_sprintf("%+.2f%%%s", v * 100, suffix)
        if ext:
            out.append("  CAGR:             %s" % pct(self["cagr"], "cagr", " (geldgewichtet, XIRR)"))
            out.append("  TTWROR:           %s" % pct(self["ttwror"], "ttwror", " (zeitgewichtet)"))
        else:
            out.append("  CAGR:             %s" % pct(self["cagr"], "cagr"))
            out.append("  TTWROR:           %s" % pct(self["ttwror"], "ttwror"))
        out.append(r_sprintf("  Endwert:          %.2f EUR", float(self["worth"][-1])))
        if ext:
            out.append(r_sprintf("  Eingezahlt:       %.2f EUR (Start + Sparraten)", float(self["invested"][-1])))
        out.append("")
        out.append("  Risiko (zeitgewichtet, ohne Einzahlungseffekte)" if ext else "  Risiko")
        out.append(_RULE)
        out.append(r_sprintf("  Max. Drawdown:    %.2f%%", s["max_drawdown"] * 100))
        # seit 1.7.0 "je Tag" und "unter dem Hoch" (result_analysis: Mittel je Phase, längste Phase Hoch bis Hoch)
        out.append(r_sprintf("  Mittl. DD je Tag: %.2f%%", s["average_drawdown"] * 100))
        out.append(r_sprintf("  Ulcer Index:      %.4f", s["ulcer_index"]))
        out.append("  Längster DD:      %s unter dem Hoch" % _n_tage(s["longest_drawdown"]))
        out.append("  Mittl. Erholung:  %s" % ("–" if _na(s["avg_recovery_time"]) else
                                              _n_tage(r_sprintf("%.0f", s["avg_recovery_time"]))))
        out.append("")
        out += ["  Kennzahlen", _RULE]

        def fr(v):
            return "–" if _na(v) else r_sprintf("%+.3f", v)
        out.append("  Sharpe:           %s" % fr(s["sharpe"]))
        out.append("  Sortino:          %s" % fr(s["sortino"]))
        out.append("  Calmar:           %s" % fr(s["calmar"]))
        out.append("  Omega:            %s" % fr(s["omega"]))
        out.append("  Gain/Pain:        %s" % fr(s["gain_to_pain"]))
        out.append("  Serenity:         %s" % fr(s["serenity"]))
        out.append("  Martin Ratio:     %s" % fr(s["martin_ratio"]))
        if ext:
            out.append("  (Calmar, Serenity, Martin mit TTWROR)")
        if len(self["worth"]) < 365:   # seit 1.6.5: Auswertung unter einem Jahr
            out.append("  " + chk_msg("e.kurz_jahr", _n_tage(len(self["worth"]))))
        out.append("")
        out += ["  Verteilung", _RULE]
        out.append(r_sprintf("  Mittel je Tag:    %+.4f%%", s["mean"] * 100))
        out.append(r_sprintf("  Std.-Abw. je Tag: %.4f%%", s["sd"] * 100))

        def num3(v, metric):
            return _undef_text(um, metric) if _na(v) else r_sprintf("%.3f", v)
        out.append("  Schiefe:          %s" % num3(s["skewness"], "skewness"))
        out.append("  Wölbung:          %s" % num3(s["kurtosis"], "kurtosis"))
        out.append("")
        tr = self.get("tax_report")
        # seit 1.7.0 sobald mit tax_profile() gerechnet wurde (open_lots vorhanden), auch bei 0 EUR
        if tr is not None and (self.get("open_lots") is not None or tr["total_taxes_paid"] > 0):
            out += ["  Steuern", _RULE]
            out.append(r_sprintf("  Gezahlte Steuern: %.2f EUR", tr["total_taxes_paid"]))
            out.append(r_sprintf("  Verlustvortrag:   %.2f EUR (§ 20) / %.2f EUR (§ 23)",
                                 tr["loss_carryforward_capital"], tr["loss_carryforward_private"]))
            otd = tr.get("open_tax_debt")
            if otd is not None and not _na(otd) and otd > 0:
                out.append(r_sprintf("  Steuerschuld:     %.2f EUR (offen, nicht gedeckt)", otd))
            if tr["sparer_pauschbetrag_annual"] > 0:
                out.append(r_sprintf("  SPB genutzt:      %.2f EUR (Ersparnis: %.2f EUR)",
                                     tr["sparer_pauschbetrag_used"], tr["sparer_pauschbetrag_tax_saved"]))
            out.append("")
        out.append(_LINE)
        return "\n".join(out)

    # ── summary.SimLevResult ─────────────────────────────────────────────
    def summary(self, verbose: bool = False) -> "SimLevSummary":
        """Zusammenfassung (R: ``summary()``); druckt nicht selbst (``verbose=True``: zusätzlich drucken)."""
        res = summary(self)
        if verbose:
            print(res.format())
        return res

    # ── Grafik ───────────────────────────────────────────────────────────
    # ``plot`` (Dashboard als SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.

class SimLevSummary(RList, _PrintFormat):
    """Ergebnis von ``summary(<SimLevResult>)`` (R-Klasse ``summary.SimLevResult``)."""

    r_class = ("summary.SimLevResult",)

    def format(self) -> str:
        x = self
        s = x["statistics"]
        n_days = x["n_days"]
        ext = bool(x.get("external_flows"))
        um = x.get("undefined_metrics")
        out = ["", _LINE, "                    SimLev Zusammenfassung                    ", _LINE, ""]
        out.append(r_sprintf("  Zeitraum:         %s (%.1f Jahre)", _n_tage(n_days), x["n_years"]))
        if x.get("start_capital") is not None and not _na(x["start_capital"]):
            out.append(r_sprintf("  Startkapital:     %.2f EUR", x["start_capital"]))
        out.append(r_sprintf("  Depotwert Starttag: %.2f EUR", x["start_value"]))
        out.append(r_sprintf("  Ende:             %.2f EUR", x["end_value"]))

        def pct(v, metric, suffix=""):
            return _undef_text(um, metric) if _na(v) else r_sprintf("%+.2f%%%s", v * 100, suffix)
        if ext:
            out.append(r_sprintf("  Eingezahlt:       %.2f EUR (Start + Sparraten)", x["invested"]))
            out.append(r_sprintf("  Gesamtrendite (zeitgewichtet): %+.2f %%", x["total_return_twr"] * 100))
            out.append(r_sprintf("  Gewinn je eingezahltem EUR:    %+.2f %% (Endwert %.2f EUR / Eingezahlt %.2f EUR - 1)",
                                 x["return_on_invested"] * 100, x["end_value"], x["invested"]))
            out.append("  CAGR:             %s" % pct(x["cagr"], "cagr", " (geldgewichtet, XIRR)"))
            out.append("  TTWROR:           %s" % pct(x["ttwror"], "ttwror", " (zeitgewichtet)"))
        else:
            out.append(r_sprintf("  Gesamtrendite:    %+.2f%%", x["total_return"] * 100))
            out.append("  CAGR:             %s" % pct(x["cagr"], "cagr"))
            out.append("  TTWROR:           %s" % pct(x["ttwror"], "ttwror"))
        out.append("")

        def fmt(val, p=False):
            if _na(val):
                return "–"
            return r_sprintf("%.2f%%", val * 100) if p else r_sprintf("%.3f", val)
        rows = [("Sharpe", fmt(s["sharpe"])), ("Sortino", fmt(s["sortino"])), ("Calmar", fmt(s["calmar"])),
                ("Omega", fmt(s["omega"])), ("Gain/Pain", fmt(s["gain_to_pain"])), ("Serenity", fmt(s["serenity"])),
                ("Martin", fmt(s["martin_ratio"])), ("Max. DD", fmt(s["max_drawdown"], True)),
                ("Mittl. DD/Tag", fmt(s["average_drawdown"], True)), ("Ulcer", fmt(s["ulcer_index"])),
                ("Längster DD", "%d d" % s["longest_drawdown"]),
                ("Mittl. Erholung", "–" if _na(s["avg_recovery_time"]) else
                 r_sprintf("%.0f d", s["avg_recovery_time"]))]
        for k, v in rows:
            out.append("  %s %s" % (k.ljust(16), v))
        if ext:
            out.append("  (Drawdowns zeitgewichtet; Calmar, Serenity, Martin mit TTWROR)")
        if n_days < 365:   # seit 1.6.5
            out.append("  " + chk_msg("e.kurz_jahr", _n_tage(n_days)))
        tr = x.get("tax_report")   # seit 1.7.0: gezahlte Steuern, sobald mit tax_profile() gerechnet wurde
        if tr is not None and (x.get("tax_profile") is True or tr["total_taxes_paid"] > 0):
            out.append(r_sprintf("  %s %.2f EUR", "Gezahlte Steuern".ljust(16), tr["total_taxes_paid"]))
        out.append("")
        out.append(_LINE)
        return "\n".join(out)


def summary(object: SimLevResult) -> SimLevSummary:
    """``summary.SimLevResult``: Kennzahlen als :class:`SimLevSummary` (druckt nicht selbst)."""
    worth = np.asarray(object["worth"], dtype=np.float64)
    n_days = int(worth.size)
    s = object["statistics"]
    ext = bool(object.get("external_flows"))
    invested = object.get("invested")
    twr = object.get("twr_index")
    res = SimLevSummary()
    # Kennzahlen im Kern (seit 1.7.0, research_vec op 64 Art 1): Jahre, Startkapital (eingezahlt am Starttag ohne die
    # Sparraten des Starttags), Gesamtrendite (seit 1.6.5 (M4) Bezug start_value plus Rate des Starttags: Kaufkosten
    # am Starttag zählen) und Rendite auf das Eingezahlte
    inv = invested is not None
    flows1 = [float(r["flows"][0]) for r in object["report"].values()] if inv else []
    w0, we = float(worth[0]), float(worth[-1])
    tw = float(twr[-1]) if ext else NA_REAL
    iv = float(invested[-1]) if inv else w0
    z = _eng_rv(1, flows1 + [w0, we, tw, float(invested[0]) if inv else NA_REAL, iv],
                [len(flows1), n_days, 1.0 if ext else 0.0, 1.0 if inv else 0.0], 4)
    res["n_days"] = n_days
    res["n_years"] = float(z[0])
    res["start_value"] = w0
    res["start_capital"] = float(z[1])
    res["end_value"] = we
    res["total_return_twr"] = float(z[2])
    res["return_on_invested"] = NA_REAL
    res["total_return"] = NA_REAL
    res["invested"] = iv
    res["cagr"] = object["cagr"]
    res["ttwror"] = object["ttwror"]
    for k in ("sharpe", "sortino", "calmar", "omega", "gain_to_pain", "serenity", "martin_ratio", "max_drawdown",
              "average_drawdown", "ulcer_index", "longest_drawdown", "avg_recovery_time"):
        res[k] = s[k]
    res["statistics"] = s
    res["tax_report"] = object.get("tax_report")
    res["tax_profile"] = object.get("open_lots") is not None   # seit 1.7.0: mit tax_profile() gerechnet
    res["undefined_metrics"] = object.get("undefined_metrics")
    res["external_flows"] = ext
    res["total_return"] = res["total_return_twr"]
    res["return_on_invested"] = float(z[3])
    return res


# plot.SimLevResult: Dashboard als SVG (wie Julias `_plot_method(plot_dashboard, "SimLevResult")`)
from ._dsh_dashboard import plot_dashboard as _plot_dashboard  # noqa: E402
from ._iau_svg import _plot_method  # noqa: E402

SimLevResult.plot = _plot_method(_plot_dashboard, "SimLevResult", strict=True)   # unbekannte Argumente: Fehler

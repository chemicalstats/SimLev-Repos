"""Signal-Analyse, statistische Tests und Heatmaps (Gegenstück zu ``r/R/aus_analysis_tests.R``).

- :func:`result_heatmap`   annualisierte (reale) Renditen je Startjahr und
  Haltedauer

Diese Datei enthält:
  SimLevHeatmap()  Ergebnis von :func:`result_heatmap` (R-Klasse ``SimLevHeatmap``).
  _plot_heatmap()
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from . import _ext as _cext
from ._r import fmt as _fmt
from ._r.rlist import RList
from ._aus_deep_analysis import _da_deflate, _da_series
from ._ind_deep_analysis import _sp
from ._iau_svg import _AnaSvg, _ana_legend, _ana_panel, _ana_ramp, _ana_rect, _ana_svg_done
from ._ipr_pruefen import chk_int1, chk_max, chk_stop  # seit 1.6.4
from ._ipr_pruefen import SL_MAX_JAHRE  # seit 1.6.4

__all__ = ["result_heatmap", "SimLevHeatmap"]


# ═══════════════════════════════════════════════════════════════════════════
# result_heatmap
# ═══════════════════════════════════════════════════════════════════════════

def result_heatmap(x, *, inflation=None, max_years=30):
    """Renditen je Startjahr und Haltedauer (annualisiert, wahlweise real).

    Annualisierte Renditen für jede Kombination aus Startjahr und Haltedauer (wie die Heatmaps von Portfolio
    Charts), wahlweise real. Zeigt auf einen Blick, wie stark das Ergebnis vom Einstiegszeitpunkt abhängt.

    Args:
        x: Eine Reihe: ``SimLevResult`` aus ``simulation()`` (verwendet wird der um Ein- und Auszahlungen
            bereinigte Wertindex aus ``result_index()``) oder ``data.frame`` mit Spalte ``date`` und einer
            Wertspalte (``value``, sonst die erste numerische Spalte; Niveaus, keine Renditen; fehlende Werte
            werden fortgeschrieben). Eine Liste mehrerer Reihen wird nicht angenommen; dafür die Funktion je
            Element aufrufen, z. B. ``lapply(liste, result_heatmap)``. Bei ``print()``/``plot()``: Objekt der
            Klasse ``SimLevHeatmap``.
        inflation: Optional für reale Renditen: ``None`` (Standard) = nominal; eine Zahl = Inflationsrate in
            Prozent p. a. (2 = 2 %), tageweise aufgezinst mit (1 + i/100)^Tage/365.25; oder ein Preisindex als
            ``data.frame(date, Wert)`` (Niveaus, z. B. VPI; jeder Wert gilt ab seinem Datum) bzw. benannter
            numerischer Vektor mit Datumsnamen. Die Werte werden durch den Index relativ zum Startdatum geteilt.
        max_years: Längste Haltedauer in Jahren (ganze Zahl, Standard 30); höchstens die Zahl der verfügbaren
            Jahre.
            Seit 1.6.4 eine ganze Zahl ≥ 1.
            Seit 1.6.4 höchstens 100.

    Returns:
        Objekt der Klasse ``SimLevHeatmap``, eine Liste mit ``matrix`` (Zeilen = Startjahr, Spalten = Haltedauer
        1, 2, ... Jahre; annualisierte Rendite als Anteil, ``NA`` wenn der Zeitraum über das Datenende
        hinausgeht), ``summary`` (DataFrame je Haltedauer: ``years``, ``min``, ``median``, ``max`` (Anteil p. a.),
        ``share_negative`` (Anteil negativer Zeiträume), ``n`` (Anzahl Zeiträume)) und ``real`` (logisch, ``True``
        mit ``inflation``). ``print()`` zeigt die Zusammenfassung für 1, 3, 5, 10, 15, 20, 25 und 30 Jahre in
        Prozent; ``plot()`` zeichnet die Heatmap (Farbskala bei +/- 25 % begrenzt).

    Details:
        Grundlage sind die Werte am letzten verfügbaren Tag jedes Kalenderjahrs. Beginnt die Reihe am 1. Januar,
        ist der erste Wert der Startwert des ersten Jahres; sonst beginnt die Tabelle mit dem ersten vollen Jahr
        (bei Handelstagsdaten ohne Wert vom 01.01. also mit dem zweiten). Ein unvollständiges letztes Kalenderjahr
        entfällt (früher wurde es wie ein volles Jahr annualisiert); als vollständig gilt es, wenn das Datenende
        um weniger als die größte Zeilenlücke der Reihe (höchstens 7 Tage) vor dem 31.12. liegt, bei Handelstagen
        also z. B. der 30.12., bei täglichen Kalenderdaten nur der 31.12. Die Daten werden nach Datum sortiert, doppelte Daten wie in ``result_analysis()``
        behandelt.
        Seit 1.6.5 zählt die Haltedauer in Kalenderjahren: fehlt ein Kalenderjahr in den Daten, bleiben die Zellen,
        die es als Start- oder Endjahr brauchen, leer (bis 1.6.4 zählten die Zeilen der Jahresend-Tabelle). Bei groben
        Daten (mittlerer Zeilenabstand über 7 Tage, z. B. Monatsdaten am Monatsersten) ist das Jahresende der letzte Wert
        im Dezember und das erste, unvollständige Jahr entfällt; bei Jahresdaten (eine Zeile je Jahr) entfällt das erste
        Jahr. Fallen alle Zeilen auf den 1.1. (Jahresdaten zum Jahresanfang), gilt jeder Wert als Jahresende des
        Vorjahres: die Rendite vom 1.1.2010 zum 1.1.2011 steht in der Zeile 2010 (bis 1.6.4 und bei anderen Daten das
        Jahr des Datums).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 4380
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["value"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        hm = simlev.result_heatmap(d, inflation=2, max_years=10)
        print(hm["matrix"].shape)
    """
    max_years = chk_int1(max_years, "result_heatmap", "max_years")   # seit 1.6.4
    chk_max(max_years, SL_MAX_JAHRE, "result_heatmap", "max_years")
    s = _da_series(x, "x")
    if inflation is not None:
        s = _da_deflate(s, inflation)
    # seit 1.7.0 im Kern (aus_heatmap_ends, aus_heatmap_matrix): Jahresenden (alle Zeilen am 1.1. -> Wert gilt als
    # Jahresende des Vorjahres; Rumpfjahr nach der größten Zeilenlücke; grobe Daten mit Dezemberwert) und Matrix
    d = np.asarray(s["date"], dtype=np.float64)
    m = len(d)
    o = np.empty(2 * m + 6)
    _cext.aus_heatmap_ends(np.ascontiguousarray(np.concatenate([d, np.asarray(s["filled"], dtype=np.float64),
                                                               np.asarray(s["value"], dtype=np.float64)]).ravel()),
                          float(m), float(max_years), o)
    if o[0] == 1:                                                     # ohne Lücken: Warnung von max wie R (seit 1.7.0)
        _sw.warn("no non-missing arguments to max; returning -Inf")
    ny = int(o[1])
    if ny < 1:
        chk_stop("b2b.m_result_heatmap")
    H = int(o[2])
    k = int(o[3])
    h = np.empty(ny * H + 5 * H + ny + 1)
    _cext.aus_heatmap_matrix(np.ascontiguousarray(np.concatenate([o[4:4 + k], o[5 + m:5 + m + k]]), dtype=np.float64),
                            float(k), float(ny), float(H), h)
    for _ in range(int(h[-1])):                                       # Spalte ohne Wert: Warnungen von min und max wie R
        _sw.warn("no non-missing arguments to min; returning Inf")   # (seit 1.7.0; bis 1.6.6 Fehler von numpy)
    for _ in range(int(h[-1])):
        _sw.warn("no non-missing arguments to max; returning -Inf")
    M = h[:ny * H].reshape((ny, H), order="F")
    Mdf = pd.DataFrame(M, index=[str(int(y)) for y in h[ny * H + 5 * H:ny * H + 5 * H + ny]],
                       columns=[str(j) for j in range(1, H + 1)])
    sv = [h[ny * H + j * H:ny * H + (j + 1) * H] for j in range(5)]
    summ = pd.DataFrame({"years": np.arange(1, H + 1, dtype=np.int64), "min": sv[0], "median": sv[1], "max": sv[2],
                         "share_negative": sv[3], "n": sv[4]}, index=[str(j) for j in range(1, H + 1)])
    return SimLevHeatmap([("matrix", Mdf), ("summary", summ), ("real", inflation is not None)])


class SimLevHeatmap(RList):
    """Ergebnis von :func:`result_heatmap` (R-Klasse ``SimLevHeatmap``)."""

    r_class = ("SimLevHeatmap",)

    def format(self):
        out = ["Renditen je Startjahr und Haltedauer (%s, annualisiert)\n\n" % ("real" if self["real"] else "nominal")]
        s = self["summary"]
        s = s[s["years"].isin([1, 3, 5, 10, 15, 20, 25, 30])]
        tab = pd.DataFrame({
            "Jahre": s["years"].to_numpy(dtype=np.int64),
            "Minimum": np.array(_pct("%.1f %%", s["min"]), dtype=object),
            "Median": np.array(_pct("%.1f %%", s["median"]), dtype=object),
            "Maximum": np.array(_pct("%.1f %%", s["max"]), dtype=object),
            "negativ": np.array(_pct("%.0f %%", s["share_negative"]), dtype=object),
            "Zeitraeume": s["n"].to_numpy(dtype=np.float64)})
        out.append(_fmt.print_data_frame(tab, row_names=False))
        return "".join(out)


def _plot_heatmap(x):
    """``plot.SimLevHeatmap`` (SVG): Heatmap Startjahr x Haltedauer (Farbskala bei ± 25 % begrenzt).

    Returns:
        :class:`simlev.SimLevPlot`; ``data``: ``heatmap`` (``start_year``, ``years``, ``value``: gezeichnete
        Zellen, annualisierte Rendite als Anteil wie in ``matrix``).
    """
    from ._iau_svg import _jl_maximum, _jl_min
    Mm = x["matrix"]
    raw = Mm.to_numpy(dtype=np.float64)
    M = 100 * raw
    fin = M[np.isfinite(M)]
    lim = _jl_min(1.0 if fin.size == 0 else _jl_maximum(np.abs(fin)), 25.0)
    pal = _ana_ramp(["#B5562B", "#F2E9DC", "#2C6E9B"], 51)
    yrs = [int(r) for r in Mm.index]
    H = M.shape[1]
    s = _AnaSvg(900, 520)
    by = max(1, -(-len(yrs) // 12))
    p = _ana_panel(s, 0, 0, 820, 520, (yrs[0] - 0.5, yrs[-1] + 0.5), (0.5, H + 0.5),
                   title="Annualisierte %s Rendite" % ("reale" if x["real"] else "nominale"), xlab="Startjahr",
                   ylab="Haltedauer (Jahre)", xticks=[float(v) for v in yrs[::by]], xlabels=[str(v) for v in yrs[::by]])
    sy, hy, vv = [], [], []
    for i in range(len(yrs)):
        for h in range(1, H + 1):
            v = float(M[i, h - 1])
            if not math.isfinite(v):
                continue
            v = -lim if v < -lim else (lim if v > lim else v)
            # seit 1.6.5: ohne Wertänderung (lim = 0) die mittlere Farbstufe
            c = pal[25] if lim == 0 else pal[min(max(int(round((v + lim) / (2 * lim) * 50)) + 1, 1), 51) - 1]
            _ana_rect(s, p, yrs[i] - 0.5, h - 0.5, yrs[i] + 0.5, h + 0.5, fill=c)
            sy.append(yrs[i])
            hy.append(h)
            vv.append(float(raw[i, h - 1]))
    for k, t in enumerate((-lim, 0.0, lim)):
        _ana_legend(s, p, [_sp("%+.0f %%", t)], [pal[(0, 25, 50)[k]]], x=830.0, y=60.0 + 20 * k, box=True)
    data = {"heatmap": pd.DataFrame({"start_year": np.array(sy, dtype=np.int64), "years": np.array(hy, dtype=np.int64),
                                     "value": np.array(vv, dtype=np.float64)})}
    return _ana_svg_done(s), data


from ._iau_svg import _plot_method  # noqa: E402


SimLevHeatmap.plot = _plot_method(_plot_heatmap, "SimLevHeatmap")


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["result_heatmap", "SimLevHeatmap"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ind_analysis_tests import _pct  # noqa: E402

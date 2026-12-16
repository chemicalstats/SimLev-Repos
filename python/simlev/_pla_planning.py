"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/pla_planning.R``).

- :func:`planning_goal`        dynamische Programmierung: welches Portfolio
  maximiert je Zeitpunkt und Vermögen die Wahrscheinlichkeit, ein Ziel zu
  erreichen (Das, Ostrov, Radhakrishnan & Srivastav 2020)

Diese Datei enthält:
  _eur()
  SimLevGoalPlan()  Ergebnis von :func:`planning_goal` (R-Klasse ``SimLevGoalPlan``).
  _plot_goalplan()
  _goal_keep()
  _goal_grid()  Vermögensgitter als Zahlen (``DA._f64(x$grid)``).
Hüllen im Modul simlev._ext: src/_ext_pla_research.cpp (Rechenarten des Bereichs).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from . import _gzu_lib as _sl_gzu
from ._r.rlist import RList
from ._r.stats_sort import _warn as _rwarn
from . import _pla_dependence_core as _dcore
from ._ind_util import _is_num_scalar
from ._ind_deep_analysis import _sp
from . import _ext as _cx
from ._iau_svg import _AnaSvg, _ana_hline, _ana_legend, _ana_panel, _ana_ramp, _ana_rect, _ana_svg_done
from ._ipr_pruefen import chk_max, chk_stop, chk_msg
from ._ipr_pruefen import SL_MAX_GITTER, SL_MAX_N, SL_MAX_TAGE  # seit 1.6.4

__all__ = ["planning_goal", "SimLevGoalPlan"]


# ═══════════════════════════════════════════════════════════════════════════
# planning_goal
# ═══════════════════════════════════════════════════════════════════════════

def planning_goal(returns, start_value, goal, horizon, *, contributions=0, n_grid=301, n_sim=5000, seed=None):
    """Zielbasierte Allokation per dynamischer Programmierung (Das et al. 2020).

    Bestimmt für jeden Zeitpunkt und jedes Vermögen das Portfolio aus einer Kandidatenliste, das die
    Wahrscheinlichkeit maximiert, zum Horizont ein Zielvermögen zu erreichen (Das et al. 2020). Ein- und
    Auszahlungen je Periode sind möglich; mit Auszahlungen und ``goal = 0`` wird die Wahrscheinlichkeit maximiert,
    dass das Geld bis zum Horizont reicht. Die Renditen werden je Periode aus der Stichprobe ``returns`` gezogen
    (unabhängig über die Zeit; Zeilen = Szenarien, gemeinsam über die Kandidaten). Die Wertfunktion wird auf einem
    logarithmischen Vermögensraster gespeichert und dazwischen linear in log(Vermögen) auf der Probit-Skala
    (``qnorm`` der Wahrscheinlichkeit, vorher auf [1e-12, 1 - 1e-12] begrenzt; bei mehrfach vorkommendem
    log(Vermögen) im Raster gilt das Mittel der Probit-Werte) interpoliert; in der letzten Periode wird die
    0/1-Zielbedingung exakt
    ausgewertet.

    Args:
        returns: Numerische Matrix (Szenarien x Kandidaten) von Brutto-Periodenrenditen (z. B. 1.05 = +5 %), z. B.
            aus ``portfolio_returns()`` (historische Perioden) oder aus Bootstrap-Pfaden. Jede Zeile ist ein
            gleich wahrscheinliches Szenario für eine Periode. Spaltennamen benennen die Kandidaten (fehlen sie:
            ``"P1"``, ``"P2"``, ...); für die Grafik aufsteigend nach Risiko sortieren.
        start_value: Startvermögen (Geldbetrag, > 0).
        goal: Zielvermögen zum Horizont (Geldbetrag in denselben Einheiten wie ``start_value``; real oder nominal,
            passend zu den Renditen). Erfolg heißt Endvermögen >= ``goal``.
        horizon: Anzahl Perioden bis zum Ziel (ganze Zahl >= 1; Periodenlänge wie die Zeilen von ``returns``, z.
            B. Jahre bei Jahresrenditen). Nicht zu verwechseln mit ``horizon`` in ``withdrawal_simulation()``
            (Objekt aus ``withdrawal_horizon()`` oder Jahre).
            Seit 1.6.4 höchstens 36600 Perioden (wie path_length: 100 Jahre in Tagen).
        contributions: Zahlung je Periode als Geldbetrag (Standard 0): Skalar oder Vektor (wird mit ``rep_len()``
            auf ``horizon`` Perioden gebracht); positiv = Einzahlung, negativ = Entnahme, jeweils zu
            Periodenbeginn vor der Rendite.
        n_grid: Anzahl Punkte des logarithmischen Vermögensrasters (Standard 301, mindestens 2; dazu Ziel und
            Startwert); mehr Punkte = genauer, aber langsamer.
            Seit 1.6.4 höchstens 10^6.
        n_sim: Anzahl Pfade der Vorwärtssimulation der optimalen Politik (Standard 5000).
            Seit 1.6.4 höchstens 10^8.
        seed: Startwert für die Vorwärtssimulation (Standard ``None``). Mit Startwert (ganze Zahl, |seed| < 2^53)
            ist das Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None``
            wird genau einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``),
            wiederholte Aufrufe liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Eingaben (seit 1.6.4): ``n_grid`` und ``n_sim`` sind ganze Zahlen.

    Returns:
        Objekt der Klasse ``SimLevGoalPlan`` (Liste):

        - ``probability``: Zielwahrscheinlichkeit der gefundenen Politik als Anteil (0.8 = 80 Prozent):
          Erfolgsquote der Vorwärtssimulation (``mean(simulation["success"])``, siehe Details, Verzerrung).
        - ``probability_se``: Simulationsfehler (Standardfehler der Vorwärtssimulation) von ``probability``
          (Anteil, aus ``n_sim``).
        - ``probability_dp``: Wert der dynamischen Programmierung (Anteil; Näherung, meist über dem Optimum).
        - ``static``: Benannter Vektor: Zielwahrscheinlichkeit (Anteil), wenn durchgehend derselbe Kandidat
          gehalten wird.
        - ``policy``: Ganzzahlige Matrix Perioden x Rasterpunkte: Nummer des optimalen Kandidaten (Spalte von
          ``returns``).
        - ``grid``: Vermögensraster (Geldbeträge, aufsteigend; Länge ``n_grid`` plus Ziel und Startwert).
        - ``value``: Liste der Länge ``horizon + 1``: Element ``t`` ist die Zielwahrscheinlichkeit je Rasterpunkt
          zu Beginn von Periode ``t`` (letztes Element: 0/1 am Horizont).
        - ``simulation``: Liste mit ``terminal`` (Endvermögen je Pfad), ``choice`` (Matrix Perioden x Pfade:
          gewählter Kandidat) und ``success`` (logisch: nie ruiniert und Endvermögen >= ``goal``).
        - ``goal``, ``start_value``, ``horizon``: Eingaben.
        - ``contributions``: Zahlungen je Periode (Länge ``horizon``).
        - ``candidates``: Namen der Kandidaten.

        Ausgabe mit ``print()``, Grafik der Politik mit ``plot()``.

    Details:
        Das Raster reicht logarithmisch gleichabständig von ``max(1e-6, m / 1000)`` (m = kleinster positiver Wert
        von ``goal`` und ``start_value``) bis ``20 * max(goal, start_value)``; ``goal`` (falls > 0) und
        ``start_value`` sind zusätzlich exakte Rasterpunkte. Unter dem kleinsten Rasterpunkt ist der Wert 0, auch
        wenn später Einzahlungen folgen (bei ``goal = 0`` der Wert am kleinsten Rasterpunkt, solange das Vermögen
        positiv ist). Fällt das Vermögen nach einer Zahlung auf 0 oder
        darunter, gilt der Pfad als gescheitert. Bei Gleichstand (Unterschied unter 1e-9) wählt die Politik den
        Kandidaten mit der geringsten Streuung der Log-Renditen (Standardabweichung von ``log(max(R, 1e-300))`` der
        Bruttorenditen R, eine Bruttorendite 0 zählt also als ``log(1e-300)``). Die Vorwärtssimulation wendet die Politik auf
        ``n_sim`` zufällige Pfade an (Kandidat des nächstniedrigeren Rasterpunkts des Vermögens vor der Zahlung).

        Seit 1.7.0: Folgt einer Einzahlung später eine Entnahme (etwa erst sparen, dann entnehmen), reicht das Raster
        bis 20 x max(``goal``, ``start_value``, Summe der Entnahmen), und über dem Raster gilt der Wert am oberen
        Rand. Bis 1.6.6 galt ein Vermögen über 20 x max(``goal``, ``start_value``) stets als Erfolg, auch wenn die
        späteren Entnahmen es aufzehrten (Proben: bis 100 % statt 0 bis 43 %). Reine Spar- und reine Entnahmepläne
        rechnen wie bisher. ``probability_se`` ist nur der Simulationsfehler der Vorwärtssimulation (aus ``n_sim``),
        nicht die Unsicherheit aus den Daten: Beruht ``returns`` auf wenigen Jahren, streut die Zielwahrscheinlichkeit
        viel stärker (ein Bootstrap von 19 Jahreszeilen um etwa 30 Prozentpunkte). Bei weniger als 100 Szenariozeilen
        warnt die Funktion.

        Verzerrung: Der DP-Wert (``probability_dp``) ist eine Näherung des Optimums und liegt typischerweise
        darüber, weil die interpolierte Wertfunktion die Zielstufe zwischen den Rasterpunkten glättet und das
        Maximum über Kandidaten diese Fehler bevorzugt (bei grobem Raster einige Prozentpunkte). Gemeldet wird
        daher als ``probability`` die in der Vorwärtssimulation erreichte Erfolgsquote der gefundenen Politik:
        eine unverzerrte Schätzung der Zielwahrscheinlichkeit einer tatsächlich umsetzbaren Politik, also im
        Erwartungswert höchstens das Optimum (Stichprobenfehler ``probability_se``). Weicht der DP-Wert um mehr
        als 4 Standardfehler plus 1 Prozentpunkt davon ab, warnt die Funktion (``n_grid`` erhöhen). Auch
        ``static`` beruht auf der interpolierten Wertfunktion und kann leicht überschätzt sein.

    Literatur:
        Das, S. R., Ostrov, D., Radhakrishnan, A. & Srivastav, D. (2020), Dynamic portfolio allocation in
        goals-based wealth management, Computational Management Science 17, 613-640.

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        a = np.array([0.2, 0.6, 1.0])
        R = np.exp(rng.normal(0.01 + 0.04 * a, 0.02 + 0.16 * a, (500, 3)))
        gp = simlev.planning_goal(R, 100000, 150000, 10, contributions=2000, n_grid=101, n_sim=1000, seed=1)
        print(gp["probability"])
    """
    if isinstance(returns, pd.DataFrame):
        cn0 = [str(c) for c in returns.columns] if not isinstance(returns.columns, pd.RangeIndex) else None
        try:
            R = returns.to_numpy(dtype=np.float64, na_value=NA_REAL)
            isnum = all(pd.api.types.is_numeric_dtype(t) and not pd.api.types.is_bool_dtype(t) for t in returns.dtypes)
        except (TypeError, ValueError):
            R, isnum = None, False
    else:
        a = np.asarray(returns)
        if a.ndim == 1:
            a = a.reshape(-1, 1)
        isnum = a.dtype.kind in "iuf"
        R = a.astype(np.float64) if isnum else None
        cn0 = None
    S, K = (R.shape if R is not None else (0, 0))
    if not isnum or not S or not K or (~np.isfinite(R)).any() or (R < 0).any():
        chk_stop("ut2.goal_returns", "planning_goal")

    def num1(v):
        a = np.atleast_1d(np.asarray(v, dtype=object)).ravel()
        return len(a) == 1 and _is_num_scalar(a[0]) and math.isfinite(float(a[0]))

    def whole(v):
        f = float(np.ravel(v)[0])
        return f == _fmt.r_round(f)

    # Meldungen ohne den Eingabewert (seit 1.6.4); n_grid und n_sim seit 1.6.4 ganzzahlig
    if not num1(start_value) or float(np.ravel(start_value)[0]) <= 0:
        chk_stop("ut2.geldbetrag_gt0", "planning_goal", "start_value")
    if not num1(goal) or float(np.ravel(goal)[0]) < 0:
        chk_stop("ut2.geldbetrag_ge0", "planning_goal", "goal")
    if not num1(horizon) or float(np.ravel(horizon)[0]) < 1 or not whole(horizon):
        chk_stop("ganz", "planning_goal", "horizon", "1")
    if not num1(n_grid) or float(np.ravel(n_grid)[0]) < 2 or not whole(n_grid):
        chk_stop("ganz", "planning_goal", "n_grid", "2")
    if not num1(n_sim) or float(np.ravel(n_sim)[0]) < 1 or not whole(n_sim):
        chk_stop("ganz", "planning_goal", "n_sim", "1")
    # seit 1.6.4 Obergrenzen (horizon in Perioden wie path_length: 36 600 = 100 Jahre in Tagen)
    chk_max(horizon, SL_MAX_TAGE, "planning_goal", "horizon")
    chk_max(n_grid, SL_MAX_GITTER, "planning_goal", "n_grid")
    chk_max(n_sim, SL_MAX_N, "planning_goal", "n_sim")
    cv = np.atleast_1d(np.asarray(contributions.to_numpy() if isinstance(contributions, pd.Series) else contributions,
                                  dtype=object)).ravel()
    if not _all_num(cv) or not len(cv) or (~np.isfinite(_as_num(cv))).any():
        chk_stop("ut2.contributions", "planning_goal")
    start_value = float(np.ravel(start_value)[0])
    goal = float(np.ravel(goal)[0])
    horizon = int(float(np.ravel(horizon)[0]))
    n_grid = float(np.ravel(n_grid)[0])
    n_sim = int(float(np.ravel(n_sim)[0]))
    cn = cn0 if cn0 is not None else ["P%d" % (j + 1) for j in range(K)]
    cvf = _as_num(cv)
    cf = np.array([cvf[i % len(cvf)] for i in range(horizon)], dtype=np.float64)
    # Raster und Rangfolge im Kern (core/slk_pla_research.h, goal_grid; bis 1.6.6 hier): Ziel und Startwert als
    # exakte Rasterpunkte, seit 1.6.5 ohne Rasterpunkte relativ näher als 1e-12 daneben
    ngr = int(math.ceil(n_grid))
    # seit 1.7.0 mit den Zahlungen: folgt einer Einzahlung später eine Entnahme, reicht das Raster bis 20 max(goal,
    # start, Summe der Entnahmen) und über ihm gilt der Wert am oberen Rand (bis 1.6.6 1); letzter Wert: 1 = weniger
    # als 100 Szenariozeilen
    gg = np.empty(int(3 + ngr + 2 + K + 1))
    x_gg = np.ascontiguousarray(np.asarray(np.concatenate((np.ravel(R, order="F"), cf)), dtype=np.float64).ravel())
    _cx.pla_goal_grid(x_gg, float(S), float(K), float(start_value), float(goal), float(ngr), 0.0, float(horizon), gg)
    wmin, wmax, ng = float(gg[0]), float(gg[1]), int(gg[2])
    grid = np.array(gg[3:3 + ng], dtype=np.float64)
    risk_rank = gg[3 + ngr + 2:3 + ngr + 2 + K]
    if gg[-1] == 1:
        _sw.warn(chk_msg("m.goal_zeilen", S))

    # Rückwärtsrekursion im Kern (core/slk_pla_research.h, goal_dp; bis 1.4.3 hier in Python); Gleichstand
    # (innerhalb 1e-9): Kandidat mit der geringsten Streuung der Log-Renditen
    dp = _dcore.goal_dp(R, grid, cf, goal, wmin, wmax, start_value, (K + 1 - risk_rank).astype(np.float64))
    for _ in range(dp["collapsed"]):                     # wie stats::approx bei gleichen log(grid)-Werten
        _rwarn("collapsing to unique 'x' values")
    static = dp["static"]
    pol = dp["policy"]
    Vt = [dp["value"][:, t].copy() for t in range(horizon + 1)]
    p_dp = float(dp["p_dp"])

    # Vorwärtssimulation der Politik im Kern (goal_forward; bis 1.6.6 hier) aus dem Hauptstrom
    term, choice, succ, kz, warn = _dcore.goal_forward(R, grid, cf, pol, start_value, goal, wmin, n_sim, p_dp,
                                                       _sl_gzu.main_stream(seed, "planning_goal"))
    sim = {"terminal": term, "choice": choice.astype(np.int64), "success": succ == 1}
    p_sim, se = float(kz[0]), float(kz[1])
    if warn:
        _sw.warn(chk_msg("m.num1_2", 100 * p_dp, 100 * p_sim))
    return SimLevGoalPlan([
        ("probability", p_sim), ("probability_se", se), ("probability_dp", p_dp),
        ("static", pd.Series(static, index=cn)), ("policy", pol), ("grid", grid), ("value", Vt),
        ("simulation", sim), ("goal", goal), ("start_value", start_value), ("horizon", horizon),
        ("contributions", cf), ("candidates", cn)])


def _eur(v):
    a = _fmt.r_round(np.atleast_1d(np.asarray(v, dtype=np.float64)))
    out = _fmt.formatC(a, format="f", digits=0, big_mark=" ")   # seit 1.6.5 (bis 1.6.4 "d": ab 2^31 "NA")
    return [str(s) for s in np.atleast_1d(out)]


class SimLevGoalPlan(RList):
    """Ergebnis von :func:`planning_goal` (R-Klasse ``SimLevGoalPlan``)."""

    r_class = ("SimLevGoalPlan",)

    def format(self):
        cf = np.asarray(self["contributions"], dtype=np.float64)
        pay = ""
        if (cf != 0).any():
            pay = ", Zahlungen %s je Periode" % "/".join(_eur(list(dict.fromkeys(cf.tolist()))))
        out = [_sp("Zielplanung: Ziel %s in %d Perioden, Start %s%s\n", _eur(self["goal"])[0], int(self["horizon"]),
                   _eur(self["start_value"])[0], pay)]
        pse = self.get("probability_se")
        out.append(_sp("Zielwahrscheinlichkeit dynamisch: %.1f %% (Vorwärtssimulation, Simulationsfehler %.1f Prozentpunkte; "
                       "DP-Wert %.1f %%)\n", 100 * self["probability"], 100 * (_NAN if pse is None else pse),
                       100 * self["probability_dp"]))
        st = self["static"]
        sv = np.asarray(st, dtype=np.float64)
        best = int(np.argmax(sv))
        out.append(_sp("Bester fester Kandidat: %s mit %.1f %%\n\n", str(st.index[best]), 100 * sv[best]))
        out.append(_fmt.print_vector(pd.Series(_fmt.r_round(100 * sv, 1), index=list(st.index))) + "\n")
        cands = list(self["candidates"])
        first = np.asarray(self["simulation"]["choice"])[0, :]
        cnt = np.bincount(first - 1, minlength=len(cands))
        out.append("\nWahl im ersten Schritt: %s" % cands[int(np.argmax(cnt))])
        return "".join(out)

    # ``plot`` (SVG, ``SimLevPlot``) wird am Modulende über ``_plot_method`` gesetzt.


def _plot_goalplan(x):
    """``plot.SimLevGoalPlan`` (SVG): optimale Kandidatenwahl je Periode und Vermögen (log10).

    Zeichnet wie Julia mit den Bausteinen der Analysegrafiken aus _iau_svg.py (``_AnaSvg``, ``_ana_panel``,
    ``_ana_rect``, …).
    Liefert ``(svg, data)``: ``policy`` mit den gezeichneten Zellen (``period``, ``wealth`` = Gitterwert,
    ``choice`` = Nummer des Kandidaten, ``candidate`` = sein Name).
    """
    g = np.asarray(_goal_grid(x), dtype=np.float64)
    goal = float(x["goal"])
    keep = _goal_keep(g, goal, float(x["start_value"]))
    P = np.asarray(x["policy"])[:, keep]
    cands = [str(c) for c in np.atleast_1d(x["candidates"])]
    K = len(cands)
    H = int(x["horizon"])
    pal = _ana_ramp(["#2C6E9B", "#F2E9DC", "#B5562B"], max(K, 1))
    gk = g[keep]
    lg = [math.log10(v) for v in gk.tolist()]
    s = _AnaSvg(900, 520)
    yr = (0.0, 1.0) if not lg else (min(lg), max(lg))
    p = _ana_panel(s, 0, 0, 800, 520, (0.5, H + 0.5), yr, title="Optimale Wahl je Zeit und Vermögen",
                   xlab="Periode", ylab="Vermögen (log10)", xticks=list(range(1, H + 1)))
    nq = len(lg)
    for t in range(1, H + 1):
        for q, y in enumerate(lg):
            lo = y if q == 0 else (lg[q - 1] + y) / 2
            hi = y if q == nq - 1 else (lg[q + 1] + y) / 2
            _ana_rect(s, p, t - 0.5, lo, t + 0.5, hi, fill=pal[min(max(int(P[t - 1, q]), 1), len(pal)) - 1])
    if goal > 0:
        _ana_hline(s, p, math.log10(goal), col="#000", dash="5,4")
    sv = float(x["start_value"])
    if sv > 0:   # seit 1.7.0: Startwert als Marke
        _ana_hline(s, p, math.log10(sv), col="#555555", dash="2,3")
    _ana_legend(s, p, cands, pal, x=800.0, y=50.0, box=True)
    ch = [int(P[t, q]) for t in range(H) for q in range(nq)]
    data = {"policy": pd.DataFrame({"period": np.array([t + 1 for t in range(H) for _ in range(nq)], dtype=np.int64),
                                    "wealth": np.array([gk[q] for _ in range(H) for q in range(nq)], dtype=np.float64),
                                    "choice": np.array(ch, dtype=np.int64),
                                    "candidate": [cands[min(max(c, 1), K) - 1] for c in ch]})}
    return _ana_svg_done(s), data


def _goal_keep(g, goal, start_value):
    """Gezeichnete Gitterwerte (seit 1.7.0, im Kern pla_goal_keep): von min(goal / 20, start_value / 2)
    bis max(3 goal, 2 start_value), bei goal <= 0 am Startwert (start_value / 20 bis 3 start_value); nur Werte > 0;
    ohne Wert im Ausschnitt alle > 0."""
    gv = np.ascontiguousarray(np.asarray(g, dtype=np.float64))
    o = np.empty(gv.size)
    _cx.pla_goal_keep(gv, float(gv.size), float(goal), float(start_value), o)
    return [i for i, v in enumerate(o.tolist()) if v == 1]


def _goal_grid(x):
    """Vermögensgitter als Zahlen (``DA._f64(x$grid)``)."""
    return [float(v) for v in np.atleast_1d(x["grid"]).tolist()]   # grid ist float64 (planning_goal)


# plot.SimLevGoalPlan (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_goalplan, "SimLevGoalPlan")``
from ._iau_svg import _plot_method  # noqa: E402

SimLevGoalPlan.plot = _plot_method(_plot_goalplan, "SimLevGoalPlan")


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["planning_goal", "SimLevGoalPlan"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_planning import _NAN  # noqa: E402
from ._kon_planning import _all_num, _as_num  # noqa: E402

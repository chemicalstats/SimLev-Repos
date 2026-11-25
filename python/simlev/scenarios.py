"""Szenarien mit eigenen Annahmen und Stresstests (Gegenstück zu ``r/R/scenarios.R``).

- :func:`scenario_entropy_pooling`   gewichtet Szenarien so um, dass sie eigene Annahmen
  ("Views") erfüllen, bei minimaler relativer Entropie (Meucci 2008)
- :func:`view_mean`, :func:`view_prob`, :func:`view_vol`   Bausteine für Annahmen
- :func:`scenario_copula`  Szenarien aus t- bzw. Gauss-Copula mit empirischen
  Rändern, optional unter Stress
- :func:`scenario_risk`     Portfolio-Kennzahlen auf (gewichteten) Szenarien
- :func:`scenario_crisis`     ein Portfolio durch historische Krisenfenster
"""
from __future__ import annotations

import math
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from . import dependence as _dep
from ._r import fmt as _fmt
from ._r.base import env_from_caller
from ._r.rlist import RList
from ._lib_linalg import bcs_rv as _bcs_rv
from ._r.rnum import r_cummax, r_cumsum, r_cumprod, r_sum
from ._util import _is_num_scalar, _match_arg
from ._util import _message
from ._r.stats_sort import _warn as _st_warn
from ._pruefen import chk_choice, chk_msg, chk_stop
from ._pruefen import flach_stop   # seit 1.6.7

__all__ = ["view_mean", "view_prob", "view_vol", "view_cor", "view_rank", "scenario_entropy_pooling", "scenario_copula",
           "scenario_risk",
           "scenario_crisis", "SimLevScenarios"]

_NAN = _fmt.NA_REAL      # R's NA_real_ (alle Verwendungen hier sind NA)


def _view_value(value, what, lo=-math.inf, hi=math.inf):
    """Zielwert einer Annahme prüfen (eine endliche Zahl, ggf. mit Bereich)."""
    a = np.atleast_1d(np.asarray(value, dtype=object)) if value is not None else np.zeros(0, dtype=object)
    ok = (a.size == 1 and _is_num_scalar(a[0]) and math.isfinite(float(a[0])) and lo <= float(a[0]) <= hi
          and not _dep.chk_is_factor(value))
    if not ok:
        if math.isfinite(lo) and math.isfinite(hi):
            rng = _fmt.sprintf(" zwischen %g und %g", lo, hi)
        elif math.isfinite(lo):
            rng = _fmt.sprintf(" >= %g", lo)
        else:
            rng = ""
        chk_stop("c.m_view_value", what, rng)   # seit 1.6.4 ohne Wert
    # seit 1.6.5: ein Element einer Liste bzw. eines Feldes als Zahl (wie Julia; bis 1.6.4 unverändert
    # weitergereicht, danach Rohfehler)
    v = a[0]
    return v if isinstance(value, (int, float)) and not isinstance(value, bool) else float(v)


def _view_op(op, fn):
    """``.view_op`` (seit 1.6.5): genau einer von "=", "<=", ">="."""
    if isinstance(op, tuple) and op == ("=", "<=", ">="):
        return "="
    chk_choice(op, fn, "op", ["=", "<=", ">="])
    return op


def view_mean(var, value, op=("=", "<=", ">=")):
    """Annahme an den Erwartungswert einer Spalte (Einheit der Spalte).

    Bausteine für die Annahmen ("Views") von ``scenario_entropy_pooling()``. Jede Funktion beschreibt nur die
    Annahme; geprüft und umgesetzt wird sie erst in ``scenario_entropy_pooling()`` auf der Szenario-Tabelle. Werte
    stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
    = -5 %), Zustandsvariablen in ihrer eigenen Einheit.

    - view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
      Einheit).
    - view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. ``"aktien < -5"``).
    - view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
      ``view_mean``-Annahme mit ``op = "="`` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite
      Moment um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die
      Standardabweichung nach der Umgewichtung davon abweichen.
    - view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe ``view_cor()``).
    - view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe ``view_rank()``).

    Args:
        var: Spaltenname der Szenario-Tabelle (Zeichenkette, Anlage oder Zustandsvariable).
        value: Zielwert: bei ``view_mean`` und ``view_vol`` in der Einheit der Spalte (bei Kursdaten Prozent je
            Periode), bei ``view_prob`` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
            ``view_vol`` >= 0, bei ``view_prob`` zwischen 0 und 1 (sonst Fehler).
        op: Art der Bedingung: ``"="`` (Standard), ``"<="`` oder ``">="``.

    Returns:
        Liste mit ``type`` (``"mean"``, ``"prob"`` oder ``"vol"``; ``view_cor``/``view_rank``: ``"cor"``,
        ``"rank"``), ``var`` bzw. ``expr``, ``value`` und ``op``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_mean("aktien", -0.2)])
        print(ep["summary"])
    """
    var = _dep.chk_name1(var, "view_mean", "var")              # seit 1.6.4
    v = _view_value(value, "view_mean")
    return {"type": "mean", "var": var, "value": v, "op": _view_op(op, "view_mean")}


def view_prob(expr, value, op=("=", "<=", ">=")):
    """Annahme an die Wahrscheinlichkeit eines Ereignisses (Ausdruck in R-Syntax über die Spalten, z. B. ``"aktien < -2 & inflation > 2"``; siehe :mod:`simlev._r.rexpr`).

    Bausteine für die Annahmen ("Views") von ``scenario_entropy_pooling()``. Jede Funktion beschreibt nur die
    Annahme; geprüft und umgesetzt wird sie erst in ``scenario_entropy_pooling()`` auf der Szenario-Tabelle. Werte
    stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
    = -5 %), Zustandsvariablen in ihrer eigenen Einheit.

    - view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
      Einheit).
    - view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. ``"aktien < -5"``).
    - view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
      ``view_mean``-Annahme mit ``op = "="`` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite
      Moment um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die
      Standardabweichung nach der Umgewichtung davon abweichen.
    - view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe ``view_cor()``).
    - view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe ``view_rank()``).

    Args:
        expr: Ereignis als Zeichenkette, ein R-Ausdruck über die Spaltennamen der Szenario-Tabelle, der einen
            logischen Wert je Szenario liefert (z. B. ``"aktien < -5 & inflation > 3"``).
            Seit 1.6.4 in R, Python und Julia gleich im gemeinsamen Ausdrucksumfang wie die Regeltexte von
            ``tactical_rules()``; auch eine Funktion der Szenario-Tabelle (Ergebnis ein Wert je Szenario).
        value: Zielwert: bei ``view_mean`` und ``view_vol`` in der Einheit der Spalte (bei Kursdaten Prozent je
            Periode), bei ``view_prob`` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
            ``view_vol`` >= 0, bei ``view_prob`` zwischen 0 und 1 (sonst Fehler).
        op: Art der Bedingung: ``"="`` (Standard), ``"<="`` oder ``">="``.

    Returns:
        Liste mit ``type`` (``"mean"``, ``"prob"`` oder ``"vol"``; ``view_cor``/``view_rank``: ``"cor"``,
        ``"rank"``), ``var`` bzw. ``expr``, ``value`` und ``op``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_prob("aktien < -2", 0.25, op=">=")])
        print(ep["summary"])
    """
    if not callable(expr):                                     # Python: auch eine Funktion (wie bisher)
        expr = _dep.chk_name1(expr, "view_prob", "expr")       # seit 1.6.4
    v = _view_value(value, "view_prob", 0, 1)
    return {"type": "prob", "expr": expr, "value": v, "op": _view_op(op, "view_prob")}


def view_vol(var, value, op=("=", "<=", ">=")):
    """Annahme an die Standardabweichung einer Spalte (Einheit der Spalte, >= 0).

    Bausteine für die Annahmen ("Views") von ``scenario_entropy_pooling()``. Jede Funktion beschreibt nur die
    Annahme; geprüft und umgesetzt wird sie erst in ``scenario_entropy_pooling()`` auf der Szenario-Tabelle. Werte
    stehen in der Einheit der Szenario-Spalten: Bei Kursdaten sind das einfache Renditen in Prozent je Periode (-5
    = -5 %), Zustandsvariablen in ihrer eigenen Einheit.

    - view_mean: Erwartungswert einer Spalte (Rendite in Prozent je Periode oder Zustandsvariable in ihrer
      Einheit).
    - view_prob: Wahrscheinlichkeit eines Ereignisses, als Ausdruck über die Spalten (z. B. ``"aktien < -5"``).
    - view_vol: Standardabweichung einer Spalte (um ihren Erwartungswert unter der Ausgangsverteilung bzw. einer
      ``view_mean``-Annahme mit ``op = "="`` für dieselbe Spalte). Umgesetzt wird die Bedingung an das zweite
      Moment um diesen festen Wert; verschiebt sich der Mittelwert durch andere Annahmen, kann die
      Standardabweichung nach der Umgewichtung davon abweichen.
    - view_cor: Korrelation zweier Spalten (seit 1.6.5, siehe ``view_cor()``).
    - view_rank: Rangfolge der Erwartungswerte mehrerer Spalten (seit 1.6.5, siehe ``view_rank()``).

    Args:
        var: Spaltenname der Szenario-Tabelle (Zeichenkette, Anlage oder Zustandsvariable).
        value: Zielwert: bei ``view_mean`` und ``view_vol`` in der Einheit der Spalte (bei Kursdaten Prozent je
            Periode), bei ``view_prob`` eine Wahrscheinlichkeit als Anteil (0.2 = 20 %). Eine endliche Zahl; bei
            ``view_vol`` >= 0, bei ``view_prob`` zwischen 0 und 1 (sonst Fehler).
        op: Art der Bedingung: ``"="`` (Standard), ``"<="`` oder ``">="``.

    Returns:
        Liste mit ``type`` (``"mean"``, ``"prob"`` oder ``"vol"``; ``view_cor``/``view_rank``: ``"cor"``,
        ``"rank"``), ``var`` bzw. ``expr``, ``value`` und ``op``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_vol("anleihen", 0.8)])
        print(ep["summary"])
    """
    var = _dep.chk_name1(var, "view_vol", "var")               # seit 1.6.4
    v = _view_value(value, "view_vol", 0)
    op = _view_op(op, "view_vol")
    if v == 0:                                                 # seit 1.6.5
        _message(chk_msg("c.view_vol0", "view_vol"))
    return {"type": "vol", "var": var, "value": v, "op": op}


def view_cor(var1, var2, value, op=("=", "<=", ">=")):
    """Annahme an die Korrelation zweier Spalten (seit 1.6.5; Meucci 2008).

    Umgesetzt als Bedingung an E[(x_1 - m_1)(x_2 - m_2)] = value · s_1 · s_2 mit festen Mitteln m und
    Standardabweichungen s: aus Annahmen ``view_mean``/``view_vol`` mit ``op = "="`` für dieselbe Spalte, sonst aus
    der Ausgangsverteilung. Seit der Prüfrunde 1.6.5 hält ``scenario_entropy_pooling()`` dazu Mittel
    und Standardabweichung beider Spalten als Gleichungen fest (Mittel m, zweites Moment um m gleich s²), damit die
    Korrelation nach der Umgewichtung die Annahme trifft. Eigene Annahmen gehen vor: kein festes Mittel für eine Spalte
    mit ``view_mean`` oder ``view_rank``, keine feste Streuung für eine Spalte mit ``view_vol``; verschieben diese
    Mittel oder Streuung, kann die Korrelation danach abweichen.

    Args:
        var1, var2: zwei verschiedene Spaltennamen der Szenario-Tabelle.
        value: Korrelation zwischen -1 und 1.
        op: Art der Bedingung: ``"="`` (Standard), ``"<="`` oder ``">="``.

    Returns:
        Liste mit ``type`` (``"cor"``), ``var`` (beide Namen), ``value`` und ``op``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_cor("aktien", "anleihen", -0.3)])
        print(ep["summary"])
    """
    fn = "view_cor"
    var1 = _dep.chk_name1(var1, fn, "var1")
    var2 = _dep.chk_name1(var2, fn, "var2")
    if var1 == var2:
        _dep.chk_stop("c.view_gleich", fn)
    return {"type": "cor", "var": [var1, var2], "value": _view_value(value, fn, -1, 1), "op": _view_op(op, fn)}


def view_rank(vars):  # noqa: A002 - Name wie in R
    """Annahme an die Rangfolge der Erwartungswerte (seit 1.6.5; Meucci 2008).

    ``vars[0] >= vars[1] >= ...``: je benachbartes Paar eine Ungleichung an die Mittel.

    Args:
        vars: mindestens zwei Spaltennamen der Szenario-Tabelle, absteigend nach Erwartungswert.

    Returns:
        Liste mit ``type`` (``"rank"``), ``var`` (die Namen), ``value`` (0) und ``op`` (``">="``).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_rank(["anleihen", "aktien"])])
        print(ep["summary"])
    """
    fn = "view_rank"
    vs = _dep._e4_names(vars, fn, "vars", no_date=False)
    if len(vs) < 2:
        _dep.chk_stop("c.view_rang", fn)
    return {"type": "rank", "var": vs, "value": 0.0, "op": ">="}


def _scen_frame(x, assets, states, frequency, fn):
    """Szenario-Tabelle aus Daten (Renditen in Prozent je Periode, Zustände verzögert).

    Seit 1.6.4 vor der Rechnung geprüft (R ``.scen_frame``): Namen ohne NA, doppelte und ``'date'``, keine
    gemeinsame Spalte; Kursdaten wie ``_e4_data``, eine fertige Tabelle bzw. Matrix nur mit Zahlenspalten."""
    assets = _dep._e4_names(assets, fn, "assets")
    states = _dep._e4_names(states, fn, "states", null_ok=True)
    _dep._e4_disjoint(assets, states, fn, "assets", "states")
    cols = [*assets, *(states or [])]
    if isinstance(x, pd.DataFrame) and "date" in x.columns:
        _dep._e4_data(x, cols, fn)
    elif isinstance(x, pd.DataFrame):
        _dep.chk_cols(x, cols, fn)
        for k in cols:
            _dep._e4_numcol(x, k, fn)
    elif not (isinstance(x, np.ndarray) and x.ndim == 2 and x.dtype.kind in "fiu"):
        _dep.chk_stop("e4.szenarien", fn)
    else:                                                      # seit 1.6.5: Matrix ohne Namen hat V1, V2, ... (wie R)
        _dep.chk_cols(pd.DataFrame(np.zeros((0, x.shape[1])), columns=["V%d" % (j + 1) for j in range(x.shape[1])]),
                      cols, fn)
    if isinstance(x, pd.DataFrame) and "date" in x.columns:
        if len(x) < 2:
            _dep.chk_stop("e4.wenige", fn)                         # seit 1.6.4 (0 oder 1 Zeile)
        rd = _dep._dep_returns(x, assets, states, frequency)
        for a in _dep._as_names(assets):
            rd[a] = _bcs_rv(5, rd[a].to_numpy(dtype=np.float64))   # Renditen in Prozent (seit 1.6.7 im Kern)
        ok = _dep._complete_rows(*[rd[c].to_numpy() for c in rd.columns])
        if int(np.sum(ok)) < 2:
            _dep.chk_stop("e4.wenige", fn)
        return rd.loc[ok]
    if isinstance(x, pd.DataFrame):
        S = x
    else:
        # sonst eine Zahlenmatrix (geprüft oben; seit 1.6.4 ohne die unerreichbaren Zweige für dict und Vektor)
        a = np.asarray(x)
        S = pd.DataFrame(a, columns=["V%d" % (j + 1) for j in range(a.shape[1])])
    for k in cols:                                             # seit 1.6.5: nur endliche Werte
        if not np.isfinite(S[k].to_numpy(dtype=np.float64)).all():
            _dep.chk_stop("e3.werte", fn, "Spalte '%s'" % k)
    return S


def _eval_expr(expr, S, env=None):
    """``as.numeric(eval(parse(text = expr), S, env))`` (R-Syntax über :mod:`simlev._r.rexpr`)."""
    from ._r import rexpr as _rexpr
    v = _dep._eval_condition(expr, S, env, fn="view_prob")
    return _rexpr.as_numeric(v) if isinstance(expr, str) else np.asarray(v)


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
                          "Mittel vorher": _dep._sprintf_vec("%.3f", s["mean_prior"].to_numpy(dtype=np.float64)),
                          "Mittel nachher": _dep._sprintf_vec("%.3f", s["mean_post"].to_numpy(dtype=np.float64)),
                          "Sd vorher": _dep._sprintf_vec("%.3f", s["sd_prior"].to_numpy(dtype=np.float64)),
                          "Sd nachher": _dep._sprintf_vec("%.3f", s["sd_post"].to_numpy(dtype=np.float64))})
        lines.append(_fmt.print_data_frame(y, row_names=False))
        lines.append("\nKorrelation nachher")
        C = x["correlation"]
        if isinstance(C, pd.DataFrame):
            lines.append(_fmt.print_matrix(pd.DataFrame(_fmt.r_round(C.to_numpy(dtype=np.float64), 3),
                                                        index=C.index, columns=C.columns)))
        else:
            lines.append(_fmt.print_matrix(_fmt.r_round(np.asarray(C, dtype=np.float64), 3)))
        return "\n".join(lines)


@env_from_caller
def scenario_entropy_pooling(x, assets, views, *, states=None, frequency=("week", "day", "month"), prior=None, env=None):
    """Entropy Pooling: Szenarien auf eigene Annahmen umgewichten.

    Sucht die Szenario-Wahrscheinlichkeiten q, die alle Annahmen erfüllen und dabei der Ausgangsverteilung p
    (Standard: gleichgewichtete Historie) am nächsten kommen, min_q Σ_j q_j log(q_j / p_j) u. d. N. Aq = b, Gq
    ≤ h, Σ q = 1. Gelöst über das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich
    Fragen stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen aus, wenn die Inflation im
    Mittel 5 % beträgt?" - alle Abhängigkeiten bleiben aus der Historie erhalten, nur die Gewichte der Szenarien
    ändern sich. Sind die Annahmen nicht (genau genug) erfüllbar, gibt die Funktion eine Warnung aus. Seit 1.7.0 wird jede
    Annahme an ihrer eigenen Größe geprüft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das Größere aus
    ihrem Zielwert und der Streuung ihrer Größe unter der Ausgangsverteilung übersteigt (bis 1.6.6 eine Schwelle nach der
    größten Annahme, so dass eine unerfüllbare Annahme neben einer Annahme in großen Einheiten ohne Warnung blieb). Eine
    zweite Warnung kommt, wenn die Lösung fast das ganze Gewicht auf ein Szenario legt (``effective_n < 2``).
    Genauigkeit: Der Optimierer trifft erfüllbare Annahmen auf etwa 1e-8 bis 4e-8 (relativ zu ``max(1, |Zielwert|)``),
    nicht auf Rechengenauigkeit; eine andere Reihenfolge der Szenarien ändert die Wahrscheinlichkeiten um bis zu etwa
    1e-9.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus; Renditen werden gebildet) oder eine
            fertige Szenario-Tabelle (DataFrame oder Matrix ohne ``date``, z. B. simulierte Renditen).
        assets: Zeichenvektor der Anlagespalten (bei Kursdaten Kursspalten).
        views: Liste von Annahmen aus ``view_mean()``, ``view_prob()``, ``view_vol()``, ``view_cor()`` und
            ``view_rank()``; eine leere Liste liefert die Ausgangsverteilung.
        states: Zeichenvektor der Zustandsspalten (z. B. Inflation, in ihrer eigenen Einheit), bei Kursdaten
            verzögert wie in ``dependence_analysis()``. ``None`` (Standard) = keine.
        frequency: Renditefrequenz bei Kursdaten: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder ``"month"``;
            bei einer fertigen Tabelle nur Beschriftung.
            Seit 1.6.6: bei ``"day"`` nur gemeinsame Handelstage aller Anlagen (Attribut ``filled``
            aus ``series_align()``, ohne ``filled`` die Regel der Indikatoren; fehlende Kurse zählen nicht); die
            Rendite reicht bis zum vorigen gemeinsamen Handelstag (wie ``calendar="intersect"``). Bis 1.6.5 jede Zeile
            mit Nullrenditen an den Feiertagen einzelner Anlagen.
        prior: Ausgangswahrscheinlichkeiten als numerischer Vektor mit einem Wert je Szenario (also je Zeile nach
            der Aufbereitung; andere Längen, negative oder nicht endliche Werte sind ein Fehler), wird auf Summe 1
            normiert. ``None`` (Standard) = gleichverteilt.
        env: Mapping für freie Variablen und Funktionen in den Ausdrücken von :func:`view_prob` (Voreinstellung:
            Namensraum des Aufrufers).

    Returns:
        Objekt der Klasse ``SimLevScenarios``, eine Liste mit ``scenarios`` (Szenario-Tabelle; bei Kursdaten mit
        ``date``, Renditen in Prozent je Periode und Zuständen), ``prob`` (neue Wahrscheinlichkeiten, Summe 1),
        ``prior``, ``effective_n`` (effektive Szenarioanzahl exp(H), H = Entropie von ``prob``), ``summary``
        (DataFrame je Anlage und Zustand: ``var``, ``mean_prior``, ``mean_post``, ``sd_prior``, ``sd_post``, in
        der Einheit der Spalte), ``correlation`` (Korrelationsmatrix der Anlagen nachher), ``assets``, ``states``,
        ``views``, ``frequency`` und ``kind`` (``"entropy_pooling"``). Methode ``print``.

    Details:
        Szenarien: Bei einem DataFrame mit Spalte ``date`` wird je Periode ein Szenario gebildet. Die Kurse werden
        wie in ``dependence_analysis()`` aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche
        bzw. Kalendermonat) und in einfache Renditen in Prozent je Periode umgerechnet, 100 (P_t / P_t-1 - 1);
        Zustandsspalten gehen mit dem Wert am Ende der Vorperiode ein, Perioden mit fehlenden Werten entfallen.
        Jede andere Eingabe wird unverändert als Szenario-Tabelle verwendet (eine Zeile je Szenario, Einheiten wie
        geliefert).

    Literatur:
        Meucci, A. (2008), Fully Flexible Views: Theory and Practice, Risk 21(10), 97-102.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        X = pd.DataFrame({"aktien": rng.normal(0.15, 2, 1000), "anleihen": rng.normal(0.05, 0.6, 1000)})
        ep = simlev.scenario_entropy_pooling(X, ["aktien", "anleihen"], [simlev.view_mean("aktien", -0.2)])
        print(ep["summary"])
    """
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="scenario_entropy_pooling")
    fn = "scenario_entropy_pooling"
    if not (isinstance(views, (list, tuple)) and all(isinstance(v, Mapping) and isinstance(v.get("type"), str)
                                                     and v.get("type") in ("mean", "prob", "vol", "cor", "rank")
                                                     for v in views)):
        _dep.chk_stop("e4.views", fn)                          # seit 1.6.4
    S = _scen_frame(x, assets, states, frequency, fn)
    assets = _dep._as_names(assets)
    states_l = _dep._as_names(states)
    Tn = len(S)
    if prior is not None:
        pa = np.atleast_1d(np.asarray(prior.to_numpy() if isinstance(prior, pd.Series) else prior))
        isnum = pa.dtype.kind in "fiu" and not _dep.chk_is_factor(prior)
        bad = (not isnum or pa.size != Tn)
        if not bad:
            pf = pa.astype(np.float64)
            bad = (not np.isfinite(pf).all()) or (pf < 0).any() or r_sum(pf) <= 0
        if bad:
            raise ValueError(chk_msg("m.scenario_entropy_pooling", Tn))   # seit 1.6.4 ohne Wert
        p = pa.astype(np.float64)
    else:
        p = None   # gleiche Gewichte rechnet der Kern (sl_scen_ep_prep)
    vars_ = [v for v in dict.fromkeys([*assets, *states_l]) if v in S.columns]
    cols = {v: S[v].to_numpy(dtype=np.float64) for v in vars_}
    mean_view = {}
    vol_view = {}
    views = list(views) if views is not None else []
    views0 = views
    for v in views:
        if v["type"] == "mean" and v["op"] == "=":
            mean_view[v["var"]] = v["value"]
        if v["type"] == "vol" and v["op"] == "=":
            vol_view[v["var"]] = v["value"]
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
    K = len(vars_)
    Xc = np.ascontiguousarray(np.vstack([cols[v] for v in vars_]) if K else np.empty((0, Tn)))   # (Spalten, Zeilen)
    own = np.array([k in mean_view for k in vars_], dtype=np.uint8)
    ctr = np.array([float(mean_view[k]) if k in mean_view else 0.0 for k in vars_], dtype=np.float64)
    m0a = np.empty(K); sdc = np.empty(K); flat = np.empty(K, dtype=np.uint8)
    p0 = p
    p = np.empty(Tn)
    _ext.slc_scen_ep_prep(Xc, Tn, K, None if prior is None else np.ascontiguousarray(p0, dtype=np.float64), own, ctr,
                          p, m0a, sdc, flat)
    m0 = {v: float(m0a[i]) for i, v in enumerate(vars_)}
    jx = {v: i for i, v in enumerate(vars_)}

    # seit 1.6.5: Korrelation mit festen Mitteln und Standardabweichungen, Rangfolge als Ungleichungen
    def mu_of(k):
        return float(mean_view[k]) if k in mean_view else m0[k]

    def sd_of(k):
        if k in vol_view:
            return float(vol_view[k])
        return float(sdc[jx[k]])
    ex = []
    for v in views:
        if v["type"] == "rank":
            vv = list(v["var"])
            ex += [{"type": "rank", "var": vv[j:j + 2], "value": 0.0, "op": ">="} for j in range(len(vv) - 1)]
        else:
            ex.append(v)
    views = ex
    for v in views:
        if v["type"] in ("cor", "rank"):
            miss = [k for k in v["var"] if k not in vars_]
            if miss:
                chk_stop("c.m_sd_of", miss[0])
    # seit 1.6.5: view_cor hält Mittel und Streuung beider Spalten fest (Gleichungen an das
    # Mittel mu_of und das zweite Moment um mu_of mit sd_of wie in der Korrelationsbedingung); eigene Annahmen gehen
    # vor (Mittel: view_mean oder view_rank mit der Spalte, Streuung: view_vol); Reihenfolge wie R
    cv = []
    for v in views:
        if v["type"] == "cor":
            cv += [k for k in v["var"] if k not in cv]
    if cv:
        own_m = {k for v in views if v["type"] in ("mean", "rank") for k in ([v["var"]] if isinstance(v["var"], str) else v["var"])}
        own_v = {v["var"] for v in views if v["type"] == "vol"}
        views = (views + [{"type": "mean", "var": k, "value": mu_of(k), "op": "="} for k in cv if k not in own_m]
                 + [{"type": "vol", "var": k, "value": sd_of(k), "op": "="} for k in cv if k not in own_v])
    # seit 1.6.7: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan); view_prob und Annahmen auf weiteren Spalten
    # der Tabelle kommen als fertige Zeilen (Spalten von F)
    rows = []
    fz = []
    for v in views:
        t = v["type"]
        f = None
        r = {"art": 0, "j1": 0, "j2": 0, "c1": 0.0, "c2": 0.0}
        if t == "cor":
            a1, a2 = v["var"]
            r.update(art=3, j1=jx[a1] + 1, j2=jx[a2] + 1, c1=mu_of(a1), c2=mu_of(a2))
        elif t == "rank":
            r.update(art=4, j1=jx[v["var"][0]] + 1, j2=jx[v["var"][1]] + 1)
        elif t == "mean":
            if isinstance(v["var"], str) and v["var"] in jx:
                r.update(art=1, j1=jx[v["var"]] + 1)
            else:
                f = S[v["var"]].to_numpy(dtype=np.float64) if v["var"] in S.columns else None
        elif t == "prob":
            f = _eval_expr(v["expr"], S, env)
            f = np.atleast_1d(np.asarray(f, dtype=np.float64))
        elif t == "vol":
            if v["var"] in S.columns:
                mu = mean_view.get(v["var"], m0.get(v["var"], _NAN))
                if mu is None or (isinstance(mu, float) and math.isnan(mu)):
                    mu = m0.get(v["var"], _NAN)
                if v["var"] in jx:
                    r.update(art=2, j1=jx[v["var"]] + 1, c1=float(mu))
                else:
                    sv = S[v["var"]]
                    # seit 1.6.7: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                    if isinstance(sv.dtype, pd.CategoricalDtype) or sv.dtype.kind not in "biuf":
                        chk_stop("c.m_sd_of", v["var"])
                    f = _bcs_rv(6, sv.to_numpy(dtype=np.float64), [float(mu)])
            else:
                f = np.zeros(0)
        else:
            raise ValueError(chk_msg("m.sd_of"))
        if r["art"] == 0 and (f is None or len(f) != Tn):
            chk_stop("c.m_sd_of", v.get("var") if v.get("var") is not None else
                                                                          "<Funktion>" if callable(v.get("expr")) else v.get("expr"))
        if t == "vol" and not (_is_num_scalar(v["value"]) and v["value"] >= 0):
            chk_stop("c.m_sd_of_2")
        val = (float(_bcs_rv(0, [float(v["value"]), float(v["value"])], [1], 1)[0]) if t == "vol" and r["art"] == 0
               else float(v["value"]))
        s1, s2 = (sd_of(v["var"][0]), sd_of(v["var"][1])) if t == "cor" else (0.0, 0.0)
        sg = {"=": 0, "<=": 1, ">=": -1}[v["op"]]
        if r["art"] == 0:
            fz.append(f)
            r["j1"] = len(fz)
        rows.append((r, val, s1, s2, sg))
    m = len(rows)
    Fc = np.ascontiguousarray(np.vstack(fz) if fz else np.empty((0, Tn)), dtype=np.float64)   # (Spalten, Zeilen)
    # seit 1.6.7 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
    # effektive Anzahl
    q = np.empty(Tn)
    vmax, effn, code, _conv = _ext.slc_scen_ep_solve(
        Xc, Tn, K, Fc, len(fz), np.array([x[0]["art"] for x in rows], dtype=np.int32),
        np.array([x[0]["j1"] for x in rows], dtype=np.int32), np.array([x[0]["j2"] for x in rows], dtype=np.int32),
        np.array([x[0]["c1"] for x in rows], dtype=np.float64), np.array([x[0]["c2"] for x in rows], dtype=np.float64),
        np.array([x[1] for x in rows], dtype=np.float64), np.array([x[2] for x in rows], dtype=np.float64),
        np.array([x[3] for x in rows], dtype=np.float64), np.array([x[4] for x in rows], dtype=np.int32), p, 1, q,
        np.empty(m))
    # seit 1.6.7 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Größe geprüft (bis 1.6.6 eine Schwelle nach der
    # größten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Lösung fast alles auf ein Szenario legt
    if code & 1:
        _sw.warn(chk_msg("c.m_gr", _fmt.sprintf("%.2e", vmax), code >> 2))
    if code & 2:
        _sw.warn(chk_msg("c.ep_effn", _fmt.sprintf("%.2f", effn)))
    # seit 1.6.7 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die Rohwarnung
    # von cov2cor (seit 1.6.5)
    ka = len(assets)
    summ_b = np.empty((4, K)); Rb = np.empty((ka, ka))
    cw = _ext.slc_scen_wstats(Xc, Tn, K, ka, p, q, summ_b, Rb)
    summ = pd.DataFrame({"var": vars_, "mean_prior": summ_b[0], "mean_post": summ_b[1], "sd_prior": summ_b[2],
                         "sd_post": summ_b[3]})
    if cw:
        _st_warn("diag(V) had non-positive or NA entries; the non-finite result may be dubious")
    Cc = Rb.T
    out = SimLevScenarios()
    out["scenarios"] = S
    out["prob"] = q
    out["prior"] = p
    out["assets"] = assets
    out["states"] = states
    out["views"] = views0
    out["effective_n"] = effn
    out["summary"] = summ
    out["correlation"] = pd.DataFrame(Cc, index=assets, columns=assets)
    out["frequency"] = frequency
    out["kind"] = "entropy_pooling"
    return out


def _matprod(A, B):
    """``A %m% B`` (slc-Matrixprodukt)."""
    return np.asarray(_dep._sl().matmul(np.asarray(A, dtype=np.float64), np.asarray(B, dtype=np.float64)),
                      dtype=np.float64)


def scenario_copula(x, assets, *, n=10000, family=("t", "gaussian"), stress=None, frequency=("week", "day", "month"),
                     seed=None, families=None, structure=None, truncation=None, criterion=("aic", "bic"),
                     independence=None, copula=None):
    """Szenarien aus einer Copula mit empirischen Rändern.

    Passt eine t-Copula (oder Gauß-Copula) an die Periodenrenditen an: Korrelationsmatrix aus Kendalls Tau (ρ =
    sin(πτ/2)), Freiheitsgrade per Profil-Likelihood auf den Rängen, Ränder empirisch. Mit ``stress`` wird bedingt
    simuliert: Die genannten Anlagen werden in ein Quantilband gezwungen (z. B. Aktien in ihre schlechtesten 5 %
    der Wochen), die übrigen folgen der bedingten Copula-Verteilung - so zeigt sich, was die Abhängigkeitsstruktur
    für die anderen Anlagen in solchen Phasen erwarten lässt (einschließlich gemeinsamer Abstürze bei der
    t-Copula).

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Anlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
        oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Args:
        x: DataFrame mit Spalte ``date`` (Date) und Kursspalten (Kursniveaus) oder fertige Tabelle von
            Periodenrenditen ohne ``date``.
        assets: Zeichenvektor der Kurs- bzw. Renditespalten.
        n: Anzahl Szenarien (ganze Zahl, Standard 10000).
            Seit 1.6.4 höchstens 10^8.
        family: Copula: ``"t"`` (Standard) oder ``"gaussian"`` (eine elliptische Copula für alle Reihen; nicht
            zusammen mit ``families``, ``structure`` oder ``copula``).
        stress: Optional benannte Liste von Quantilbändern je Anlage als Anteile ``[von, bis]`` mit 0 <= von < bis
            <= 1, z. B. ``{"aktien": [0, 0.05]}`` (schlechteste 5 % der Perioden). Unbenannte Einträge, unbekannte
            Anlagen und ungültige Bänder sind ein Fehler. ``None`` (Standard) = unbedingte Simulation.
            Die Randverteilungen sind empirisch und enden am historischen Minimum bzw. Maximum: Stress-Szenarien
            werden nie schlechter als die schlechteste beobachtete Periode, und ein Band unter 1/T häuft sich auf
            diesem Wert. Reicht ein Band unter 1/T bzw. über 1 - 1/T (T = Anzahl Perioden), kommt seit 1.6.5 ein
            Hinweis.
        frequency: Renditefrequenz bei Kursdaten: ``"week"`` (Standard, ISO-Woche), ``"day"`` oder ``"month"``.
        seed: Startwert der Ziehung. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis reproduzierbar und
            der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal ein Startwert aus dem
            Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe liefern dann
            verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.
        families: Seit 1.6.6: Kandidaten je Paar wie in ``copula_vine_fit()`` (``"all"`` oder Namen; ein Name ohne
            Rotation steht für alle zum Vorzeichen von Kendalls Tau passenden Drehungen). Mit ``families``,
            ``structure`` oder ``copula`` rechnet die Funktion mit einer Paar-Copula (zwei Reihen) bzw. Vine-Copula
            (ab drei Reihen) statt der einen elliptischen Copula. ``None`` (Standard) = bisheriger Weg.
        structure: Seit 1.6.6: ``"rvine"``, ``"cvine"`` oder ``"dvine"`` (ab drei Reihen; ohne Angabe bei gesetztem
            ``families`` ``"rvine"``). ``None`` (Standard) = bisheriger Weg, sofern ``families`` und ``copula``
            fehlen.
        truncation, criterion, independence: Seit 1.6.6: wie in ``copula_vine_fit()`` (Kürzung, ``"aic"`` oder
            ``"bic"``, Unabhängigkeitstest); nur zusammen mit ``families`` oder ``structure``.
        copula: Seit 1.6.6: fertige Anpassung aus ``copula_vine_fit()`` an dieselben ``assets`` (wiederverwendbar
            für mehrere Stress-Fälle; die Ränder kommen aus ``x``). Dann sind ``families``, ``structure``,
            ``truncation``, ``criterion`` und ``independence`` nicht anzugeben.

    Returns:
        Objekt der Klasse ``SimLevScenarios`` mit ``scenarios`` (DataFrame mit ``n`` Zeilen, eine Spalte je
        Anlage, in der Einheit der Eingangsrenditen, bei Kursdaten Prozent je Periode), ``prob`` und ``prior`` (je
        1 / n), ``effective_n`` (= n), ``copula`` (Liste: ``family``, ``correlation``, ``df``; ``Inf`` bei
        ``"gaussian"``; seit 1.6.6 im neuen Weg ``family`` = Struktur ``"rvine"``/``"cvine"``/``"dvine"`` bzw. Name
        der Paar-Copula, ``correlation`` = sin(πτ/2) (nur beschreibend), ``df`` = NA und ``vine`` (Ergebnis von
        ``copula_vine_fit()``) bzw. bei zwei Reihen ``pair`` (Tabelle der Paar-Copula) und ``criterion``),
        ``stress``, ``summary`` (``var``, ``mean_prior``, ``sd_prior`` der Historie,
        ``mean_post``, ``sd_post`` der Szenarien), ``correlation`` (Pearson-Korrelation der Szenarien),
        ``assets``, ``frequency``, ``kind`` (``"copula"``). Methode ``print``; weiter mit ``scenario_risk()``.

    Details:
        Die Periodenrenditen werden wie bei ``scenario_entropy_pooling()`` gebildet (einfache Renditen in Prozent
        je Periode aus Kursdaten; eine fertige Tabelle ohne ``date`` wird unverändert verwendet). Die Ränder sind
        die empirischen Quantilfunktionen mit linearer Interpolation; simulierte Werte liegen daher nie außerhalb
        der historischen Spannweite. Die Freiheitsgrade werden im Bereich 2.1 bis 100 gesucht; liegen sie an der
        Obergrenze 100, gibt die Funktion seit 1.6.6 einen Hinweis (die Daten sind dann von der Gauß-Copula kaum zu
        unterscheiden). Bei einer Anlage in
        ``stress`` wird ihr Quantil gleichverteilt im Band gezogen; bei mehreren werden deren Werte gemeinsam aus
        der Copula gezogen und nur Ziehungen behalten, die in allen Bändern liegen (Verwerfungsverfahren, exakt
        bedingt; bei einer gemeinsamen Trefferquote, die nach 5e7 Ziehungen keine ``n`` Treffer liefert, bricht
        die Funktion ab; seit 1.7.0 schon früher, sobald die bisherige Trefferquote auch mit einem Zuschlag von rund
        fünf Standardabweichungen keine ``n`` Treffer bis 5e7 Ziehungen erwarten lässt).

        Seit 1.6.6 (neuer Weg mit ``families``, ``structure`` oder ``copula``): Paar- bzw. Vine-Copula aus
        ``copula_vine_fit()``, Simulation über die inverse Rosenblatt-Transformation (je Szenario d gleichverteilte
        Zahlen in der Ziehreihenfolge der Vine). Mit ``stress`` steht die Stress-Anlage mit dem schmalsten Band
        (Gleichstand: die zuerst genannte) vorn in der Ziehreihenfolge und wird gleichverteilt im Band gezogen;
        jede Vine erlaubt jede Reihe als erste, das Modell bleibt dasselbe wie ohne ``stress``. Weitere
        Stress-Anlagen stehen so früh wie möglich; eine Ziehung wird verworfen, sobald eine ihr Band verfehlt
        (exakt bedingt; Obergrenze 5e7 Ziehungen wie oben, Hinweis bei mehr als 100 Ziehungen je Szenario). Ohne
        die neuen Angaben rechnet die Funktion Bit für Bit wie bis 1.6.5.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        e = rng.normal(size=n)
        d["aktien"] = 100 * np.cumprod(1 + 0.01 * e)
        d["anleihen"] = 100 * np.cumprod(1 + 0.004 * (0.3 * e + rng.normal(size=n)))
        cs = simlev.scenario_copula(d, ["aktien", "anleihen"], n=2000, stress={"aktien": [0, 0.05]}, seed=1)
        print(simlev.scenario_risk(cs, {"aktien": 0.6, "anleihen": 0.4}))
    """
    # seit 1.6.6: Paar- bzw. Vine-Copula nur mit families, structure oder copula;
    # ohne diese Angaben wie bisher (eine elliptische Copula, gleiche Bits)
    if families is not None or structure is not None or copula is not None:
        return _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation,
                                 criterion, independence, copula)
    if (truncation is not None or not (isinstance(criterion, (tuple, list)) and list(criterion) == ["aic", "bic"])
            or independence is not None):
        chk_stop("co2.copula_alt")
    family = _match_arg(family, ("t", "gaussian"), "family", fn="scenario_copula")
    frequency = _match_arg(frequency, ("week", "day", "month"), "frequency", fn="scenario_copula")
    fn = "scenario_copula"
    n = int(_dep._e4_count(n, fn, "n"))
    S = _scen_frame(x, assets, None, frequency, fn)
    assets = _dep._as_names(assets)
    X = S[assets].to_numpy(dtype=np.float64)
    Tn, k = X.shape
    flach_stop(fn, X, list(assets))                   # seit 1.6.7: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    Xc = np.ascontiguousarray(X.T)                    # spaltenweise (Spalten, Zeilen)
    sl = _dep._sl()
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_cop_fit): Pseudo-Beobachtungen, Kendall-Matrix, R = sin(pi tau / 2)
    # mit Eigenwertkorrektur, nu der t-Copula (Suchbereich 2.1 bis 100) und Randhinweis als Merker
    th = sl.nthreads() if family == "t" else 1
    Rb = np.empty((k, k)); flat = np.zeros(k, dtype=np.uint8)
    nu, korr, rand, sdk = _ext.slc_scen_cop_fit(Xc, int(Tn), int(k), 0 if family == "t" else 1, int(th), Rb, flat)
    if sdk:
        _st_warn("the standard deviation is zero")
    R = np.ascontiguousarray(Rb.T)
    # seit 1.6.6: Hinweis bei nu an der Obergrenze 100 (Szenarien unverändert)
    if rand & 1:
        _message(chk_msg("bi.copula_nu_rand", fn, _fmt.format(nu, digits=6)))
    if stress is not None:
        _scen_stress_check(stress, assets, Tn, fn)
    rs = sl.main_stream(seed, "scenario_copula")                         # Hauptstrom
    st = [] if stress is None else [assets.index(a) + 1 for a in stress.keys()]
    lo = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[0]) for b in stress.values()]
    hi = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[1]) for b in stress.values()]
    # seit 1.6.7 im Kern (sl_scen_cop_draw): Ziehung ohne, mit einem und mit mehreren Bändern (Verwerfung, höchstens
    # 5e7 Zeilen), übrige Anlagen bedingt
    Zb = np.empty((k, n)); res = []
    sl._with_state(rs, lambda state: res.append(_ext.slc_scen_cop_draw(
        state, int(n), int(k), Rb, float(nu), np.array(st, dtype=np.int32), np.array(lo, dtype=np.float64),
        np.array(hi, dtype=np.float64), int(th), Zb)))
    hits, drawn = res[0]
    if hits < n:
        chk_stop("c.m_draw", _fmt.sprintf("%.1e", hits / drawn), _fmt.sprintf("%.0e", drawn))
    cop = {"family": family, "correlation": pd.DataFrame(R, index=assets, columns=assets) if not korr else R, "df": nu}
    return _scen_cop_out(Xc, Tn, Zb, n, 0 if math.isfinite(nu) else 1, nu, th, assets, frequency, stress, cop)


def _scen_cop_out(Xc, Tn, Zb, n, art, nu, th, assets, frequency, stress, cop):
    """Ränder, Zusammenfassung und Ergebnis beider Wege (seit 1.6.7 im Kern, ``sl_scen_cop_margins``):
    ``Y[:, j] = approx((1..T - 0.5) / T, sort(X[:, j]), V[:, j], rule = 2)`` mit V = pt bzw. pnorm der Ziehung
    (art 0, 1) oder der gleichverteilten Ziehung der Vine (art 2). Xc, Zb spaltenweise (Spalten, Zeilen)."""
    k = len(assets)
    Yb = np.empty((k, n)); summ = np.empty((4, k)); Cb = np.empty((k, k))
    sd0 = _ext.slc_scen_cop_margins(Xc, int(Tn), int(k), Zb, int(n), int(art), float(nu), int(th), Yb, summ, Cb)
    Y = Yb.T
    out = SimLevScenarios()
    out["scenarios"] = pd.DataFrame(Y, columns=assets)
    w1 = _bcs_rv(7, [], [n], 1)[0]                              # gleiche Gewichte (seit 1.6.7 im Kern)
    out["prob"] = np.full(n, w1)
    out["prior"] = np.full(n, w1)
    out["assets"] = assets
    out["states"] = None
    out["effective_n"] = n
    out["copula"] = cop
    out["stress"] = stress
    out["summary"] = pd.DataFrame({"var": assets, "mean_prior": summ[0].copy(), "mean_post": summ[1].copy(),
                                   "sd_prior": summ[2].copy(), "sd_post": summ[3].copy()})
    if sd0:
        _st_warn("the standard deviation is zero")
    out["correlation"] = pd.DataFrame(np.ascontiguousarray(Cb.T), index=assets, columns=assets)
    out["frequency"] = frequency
    out["kind"] = "copula"
    return out


def _scen_stress_check(stress, assets, Tn, fn):
    """Stress-Angabe prüfen wie der bisherige Weg (R ``.scen_stress_check``); Ergebnis Liste (Name, Band)."""
    from collections.abc import Mapping as _Mapping
    if not isinstance(stress, _Mapping) or not len(stress) or any(str(k) == "" for k in stress.keys()):
        chk_stop("c.m_ll_t")
    unk = [a for a in stress.keys() if a not in assets]
    if unk:
        raise ValueError(chk_msg("m.ll_t", ", ".join("'%s'" % u for u in unk), ", ".join(assets)))
    for a, b in stress.items():
        ba = np.atleast_1d(np.asarray(b, dtype=object))
        good = (ba.size == 2 and all(_is_num_scalar(v) for v in ba) and all(math.isfinite(float(v)) for v in ba)
                and float(ba[0]) >= 0 and float(ba[1]) <= 1 and float(ba[0]) < float(ba[1]))
        if not good:
            chk_stop("c.m_ll_t_2", a)
    for a, b in stress.items():
        ba = np.atleast_1d(np.asarray(b, dtype=object))
        if float(ba[0]) < 1 / Tn or float(ba[1]) > 1 - 1 / Tn:
            _message(chk_msg("c.copula_rand", fn, a, Tn))


def _scen_copula_vine(x, assets, n, family, stress, frequency, seed, families, structure, truncation, criterion,
                      independence, copula):
    """Neuer Weg (seit 1.6.6) wie R ``.scen_copula_vine``: Paar- bzw. Vine-Copula, Simulation im Kern."""
    from . import vine as _vine
    fn = "scenario_copula"
    if not (isinstance(family, (tuple, list)) and list(family) == ["t", "gaussian"]):
        chk_stop("co2.copula_family")
    frequency = _match_arg(frequency, ("week", "day", "month"))
    n = int(_dep._e4_count(n, fn, "n"))
    if copula is not None:
        if not isinstance(copula, _vine.SimLevVine):
            chk_stop("co2.copula_copula")
        if (families is not None or structure is not None or truncation is not None or independence is not None
                or not (isinstance(criterion, (tuple, list)) and list(criterion) == ["aic", "bic"])):
            chk_stop("co2.copula_fest")
    S = _scen_frame(x, assets, None, frequency, fn)
    assets = _dep._as_names(assets)
    X = S[assets].to_numpy(dtype=np.float64)
    Tn, k = X.shape
    if copula is not None and list(copula["assets"]) != list(assets):
        chk_stop("co2.copula_assets", ", ".join(copula["assets"]))
    if stress is not None:
        _scen_stress_check(stress, assets, Tn, fn)
    fit = _vine._vine_fit_X(X, assets, families, structure, truncation, criterion, independence, None, fn) \
        if copula is None else copula
    ed = _vine._vine_edges(fit)
    st = [] if stress is None else [assets.index(a) + 1 for a in stress.keys()]
    lo = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[0]) for b in stress.values()]
    hi = [] if stress is None else [float(np.asarray(b, dtype=np.float64)[1]) for b in stress.values()]
    rng = _dep._sl()
    rs = rng.main_stream(seed, fn)                                       # Hauptstrom
    U = np.zeros(k * n, dtype=np.float64)
    res = []
    rng._with_state(rs, lambda state: res.append(_ext.slc_vine_sim(
        state, ed["M"], int(ed["d"]), ed["var1"], ed["var2"], ed["fam"], ed["rot"], ed["par"], int(n),
        np.array(st, dtype=np.int32), np.array(lo, dtype=np.float64), np.array(hi, dtype=np.float64), rng.nthreads(),
        U)))
    hits, drawn, flag = res[0]
    if hits < n:
        chk_stop("c.m_draw", _fmt.sprintf("%.1e", hits / drawn), _fmt.sprintf("%.0e", drawn))
    if len(st) > 1 and drawn > 100 * n:
        _message(chk_msg("co2.copula_treffer", _fmt.sprintf("%.1e", n / drawn), _fmt.sprintf("%.0e", drawn), n))
    if flag:
        _message(chk_msg("co2.vine_umkehr", fn))
    tauM = fit["tau"].to_numpy(dtype=np.float64)
    R = pd.DataFrame(_bcs_rv(8, tauM).reshape(tauM.shape), index=list(assets), columns=list(assets))   # seit 1.6.7 im Kern
    if k == 2:
        cop = {"family": fit["pairs"]["family"][0], "correlation": R, "df": _fmt.NA_REAL, "pair": fit["pairs"],
               "criterion": fit["criterion"]}
    else:
        cop = {"family": fit["structure"], "correlation": R, "df": _fmt.NA_REAL, "vine": fit}
    return _scen_cop_out(np.ascontiguousarray(X.T), Tn, U, n, 2, _fmt.NA_REAL, 1, assets, frequency, stress, cop)


def _scen_copula_line(x):
    """Kopfzeile der Copula in ``print`` (seit 1.6.6 auch Paar- und Vine-Copula), wie R ``.scen_copula_line``."""
    cop = x["copula"]
    st = x.get("stress")
    extra = ""
    if st:
        extra = ", Stress: " + "; ".join(_fmt.sprintf("%s in [%g, %g]", k, float(np.asarray(b, float)[0]),
                                                     float(np.asarray(b, float)[1])) for k, b in st.items())
    if cop.get("vine") is not None:
        from . import vine as _vine
        v = cop["vine"]
        return _fmt.sprintf("Copula: %s, %d Reihen, %d Paare (%s), Kriterium %s%s", _vine._LAB[v["structure"]],
                            len(v["assets"]), len(v["pairs"]), _vine._vine_counts(list(v["pairs"]["family"])),
                            v["criterion"].upper(), extra)
    if cop.get("pair") is not None:
        return _fmt.sprintf("Copula: Paar-Copula %s, Kriterium %s%s", cop["family"], cop["criterion"].upper(), extra)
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
    kleinste Szenariorendite, bei der die kumulierte Wahrscheinlichkeit den Wert erreicht. Der CVaR ist der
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
        Benannter numerischer Vektor: ``mean``, ``volatility``, ``var``, ``cvar`` (Verluste positiv), ``q05``,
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
            and not _dep.chk_is_factor(alpha)):                # seit 1.6.4 ohne Wert
        chk_stop("c.m_scenario_risk_2")
    alpha = float(av[0])
    names, vals = _named_weights(weights)
    if (not _isnum_arr(vals) or names is None or not names or any(nm_ == "" for nm_ in names)
            or _dep.chk_is_factor(weights)):                   # seit 1.6.4 auch leer wie R
        chk_stop("c.m_scenario_risk_3")
    if not np.isfinite(np.asarray(vals, dtype=np.float64)).all():
        _dep.chk_stop("e3.werte", "scenario_risk", "weights")   # seit 1.6.4
    if len(set(names)) < len(names):
        _dep.chk_stop("e2.doppelt", "scenario_risk", "weights")
    unk = [nm_ for nm_ in names if nm_ not in x["scenarios"].columns]
    if unk:
        raise ValueError(chk_msg("m.scenario_risk", ", ".join("'%s'" % u for u in dict.fromkeys(unk))))
    w = np.asarray(vals, dtype=np.float64)
    X = x["scenarios"][names].to_numpy(dtype=np.float64)
    q = np.asarray(x["prob"], dtype=np.float64)
    r = _matprod(X, w.reshape(-1, 1)).ravel()
    # seit 1.6.7 im Kern (research_vec op 25; Quantile mit Toleranz, CVaR nach Rockafellar & Uryasev)
    from ._signals_core import research_vec
    o = research_vec(25, np.concatenate([r, q]), [float(r.size), float(alpha)], 8)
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
    außerhalb des Datenzeitraums (oder mit fehlendem Startkurs einer Anlage) werden übersprungen; liegt keine im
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
        Portfolios im Fenster in Prozent, negativ), ``days_to_recover`` (Kalendertage ab Fensterende, bis der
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
    if (not _isnum_arr(vals) or names is None or not names or any(nm_ == "" for nm_ in names) or _dep.chk_is_factor(weights)
            or not np.isfinite(np.asarray(vals, dtype=np.float64)).all()):
        chk_stop("c.m_scenario_crisis_3")
    if len(set(names)) < len(names):
        _dep.chk_stop("e2.doppelt", fn, "weights")             # seit 1.6.4
    unk = [nm_ for nm_ in names if nm_ not in [c for c in data.columns if c != "date"]]
    if unk:
        raise ValueError(chk_msg("m.scenario_crisis", ", ".join("'%s'" % u for u in dict.fromkeys(unk))))
    _dep.chk_col_nofactor(data, "date", fn)                    # seit 1.6.4
    for k in names:
        _dep._e4_numcol(data, k, fn)
    for k in ("start", "end"):
        if _dep.chk_is_factor(crises[k]):
            _dep.chk_stop("spalte_faktor", fn, k)
    rebalance = _dep.chk_bool1(rebalance, fn, "rebalance")
    wv = np.asarray(vals, dtype=np.float64)
    if r_sum(wv) <= 0:
        _dep.chk_stop("ut3.krise_summe", fn)                   # seit 1.6.4 ohne Wert und Zusatz
    # seit 1.6.5: Anlage mit dem Namen einer Ergebnisspalte ist ein Fehler
    res_cols = ["crisis", "start", "end", "portfolio", "max_drawdown", "days_to_recover"] + \
        (["days_to_recover_rebalanced"] if rebalance else [])
    kol = [k for k in dict.fromkeys(names) if k in res_cols]
    if kol:
        _dep.chk_stop("c.krise_name", fn, ", ".join("'%s'" % k for k in kol))
    data = _dep._dep_sort_dates(data)
    d = _dep._dates_arr(data["date"].to_numpy())
    dd = _dep._days(d)
    cs = _dep._days(_dep._to_date(crises["start"], "scenario_crisis: crises$start"))
    ce = _dep._days(_dep._to_date(crises["end"], "scenario_crisis: crises$end"))
    P = np.column_stack([_dep._fill_na(_dep._dep_check_prices(_dep._num(data[a]), a, d), "locf", keep_leading=True)
                         for a in names])
    # seit 1.6.7 im Kern (core/slc_scen.cpp, sl_scen_crisis): Fenster, Portfolio, Drawdown, Erholung je Krise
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
        _dep.chk_stop("c.krise_keine", fn)                     # seit 1.6.5 mit Funktionsnamen
    out = pd.DataFrame(rows, columns=res_cols + list(dict.fromkeys(names)))
    out["start"] = out["start"].to_numpy(dtype="datetime64[D]")
    out["end"] = out["end"].to_numpy(dtype="datetime64[D]")
    return out


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), __all__)  # scenario_entropy_pooling: env aus dem Aufrufer (env_from_caller)

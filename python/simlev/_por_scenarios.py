"""Szenarien mit eigenen Annahmen und Stresstests (Gegenstück zu ``r/R/por_scenarios.R``).

- :func:`scenario_entropy_pooling`   gewichtet Szenarien so um, dass sie eigene Annahmen
  ("Views") erfüllen, bei minimaler relativer Entropie (Meucci 2008)
- :func:`view_mean`, :func:`view_prob`, :func:`view_vol`   Bausteine für Annahmen

Diese Datei enthält:
  _view_value()  Zielwert einer Annahme prüfen (eine endliche Zahl, ggf. mit Bereich).
  _view_op()  ``.view_op`` (seit 1.6.5): genau einer von "=", "<=", ">=".
  view_cor()  Annahme an die Korrelation zweier Spalten (seit 1.6.5; Meucci 2008).
  view_rank()  Annahme an die Rangfolge der Erwartungswerte (seit 1.6.5; Meucci 2008).
  _eval_expr()
Hüllen im Modul simlev._ext: src/_ext_por.cpp (slc_scen_ep_prep, slc_scen_ep_solve, slc_scen_wstats); Rechnung in
  slc_por_scen.cpp, slc_por_scen.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from . import _gnu_dependence as _dep_gnu, _abh_dependence as _dep_abh
from ._r import fmt as _fmt
from ._ipr_pruefen import env_from_caller
from ._r.rnum import r_sum
from ._ind_util import _is_num_scalar
from ._ipr_pruefen import _match_arg
from ._gnu_util import _message
from ._r.stats_sort import _warn as _st_warn
from ._ipr_pruefen import chk_choice, chk_msg, chk_stop

__all__ = ["view_mean", "view_prob", "view_vol", "view_cor", "view_rank", "scenario_entropy_pooling"]


def _view_value(value, what, lo=-math.inf, hi=math.inf):
    """Zielwert einer Annahme prüfen (eine endliche Zahl, ggf. mit Bereich)."""
    a = np.atleast_1d(np.asarray(value, dtype=object)) if value is not None else np.zeros(0, dtype=object)
    ok = (a.size == 1 and _is_num_scalar(a[0]) and math.isfinite(float(a[0])) and lo <= float(a[0]) <= hi
          and not _dep_gnu.chk_is_factor(value))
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
    var = _dep_gnu.chk_name1(var, "view_mean", "var")              # seit 1.6.4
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
        expr = _dep_gnu.chk_name1(expr, "view_prob", "expr")       # seit 1.6.4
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
    var = _dep_gnu.chk_name1(var, "view_vol", "var")               # seit 1.6.4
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
    var1 = _dep_gnu.chk_name1(var1, fn, "var1")
    var2 = _dep_gnu.chk_name1(var2, fn, "var2")
    if var1 == var2:
        _dep_gnu.chk_stop("c.view_gleich", fn)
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
    vs = _dep_abh._e4_names(vars, fn, "vars", no_date=False)
    if len(vs) < 2:
        _dep_gnu.chk_stop("c.view_rang", fn)
    return {"type": "rank", "var": vs, "value": 0.0, "op": ">="}


def _eval_expr(expr, S, env=None):
    """``as.numeric(eval(parse(text = expr), S, env))`` (R-Syntax über :mod:`simlev._r.rexpr`)."""
    from ._r import rexpr as _rexpr
    v = _dep_gnu._eval_condition(expr, S, env, fn="view_prob")
    return _rexpr.as_numeric(v) if isinstance(expr, str) else np.asarray(v)


@env_from_caller
def scenario_entropy_pooling(x, assets, views, *, states=None, frequency=("week", "day", "month"), prior=None, env=None):
    """Entropy Pooling: Szenarien auf eigene Annahmen umgewichten.

    Sucht die Szenario-Wahrscheinlichkeiten q, die alle Annahmen erfüllen und dabei der Ausgangsverteilung p
    (Standard: gleichgewichtete Historie) am nächsten kommen, min_q Σ_j q_j log(q_j / p_j) u. d. N. Aq = b, Gq
    ≤ h, Σ q = 1. Gelöst über das duale Problem (projizierter BFGS der C-Bibliothek von SimLev). Damit lassen sich
    Fragen stellen wie: "Wie sieht die gemeinsame Verteilung von Aktien und Anleihen aus, wenn die Inflation im
    Mittel 5 % beträgt?" - die Szenarien bleiben die der Historie, nur ihre Gewichte ändern sich (damit
    kann sich auch die Abhängigkeit ändern). Sind die Annahmen nicht (genau genug) erfüllbar, gibt die Funktion eine Warnung aus. Seit 1.7.0 wird jede
    Annahme an ihrer eigenen Größe geprüft: verfehlt gilt eine Bedingung, wenn ihre Abweichung 1e-4 mal das Größere aus
    ihrem Zielwert und der Streuung ihrer Größe unter der Ausgangsverteilung übersteigt (bis 1.6.6 eine Schwelle nach der
    größten Annahme, so dass eine unerfüllbare Annahme neben einer Annahme in großen Einheiten ohne Warnung blieb). Bei
    ``view_vol`` ist die Bedingung das zweite Moment: Zielwert ist das Quadrat des angenommenen Werts, Größe die
    quadrierte Abweichung vom festen Mittelwert (Varianzeinheit, nicht Einheit der Annahme). Eine zweite Warnung kommt, wenn die Lösung fast das ganze Gewicht auf ein Szenario legt (``effective_n < 2``).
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
        _dep_gnu.chk_stop("e4.views", fn)                          # seit 1.6.4
    S = _scen_frame(x, assets, states, frequency, fn)
    assets = _dep_abh._as_names(assets)
    states_l = _dep_abh._as_names(states)
    Tn = len(S)
    if prior is not None:
        pa = np.atleast_1d(np.asarray(prior.to_numpy() if isinstance(prior, pd.Series) else prior))
        isnum = pa.dtype.kind in "fiu" and not _dep_gnu.chk_is_factor(prior)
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
    # seit 1.7.0 im Kern (core/slc_por_scen.cpp, sl_scen_ep_prep): p = prior / sum(prior), m0 = sum(p x), sd_of um mu_of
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
    # seit 1.7.0: Zeilen der Annahmen auf vars rechnet der Kern (Bauplan); view_prob und Annahmen auf weiteren Spalten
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
                    # seit 1.7.0: Spalte ohne Zahlen in allen Sprachen mit derselben Meldung abgelehnt
                    if isinstance(sv.dtype, pd.CategoricalDtype) or sv.dtype.kind not in "biuf":
                        chk_stop("c.m_sd_of", v["var"])
                    x_sv = np.ascontiguousarray(np.asarray(sv.to_numpy(dtype=np.float64), dtype=np.float64).ravel())
                    f = np.empty(int(x_sv.size))
                    _ext.por_sq_dev(x_sv, float(mu), f)
            else:
                f = np.zeros(0)
        else:
            raise ValueError(chk_msg("m.sd_of"))
        if r["art"] == 0 and (f is None or len(f) != Tn):
            chk_stop("c.m_sd_of", v.get("var") if v.get("var") is not None else
                                                                          "<Funktion>" if callable(v.get("expr")) else v.get("expr"))
        if t == "vol" and not (_is_num_scalar(v["value"]) and v["value"] >= 0):
            chk_stop("c.m_sd_of_2")
        if t == "vol" and r["art"] == 0:
            vv = np.empty(1)
            _ext.kon_mul(np.array([float(v["value"]), float(v["value"])], dtype=np.float64), 1.0, vv)
            val = float(vv[0])
        else:
            val = float(v["value"])
        s1, s2 = (sd_of(v["var"][0]), sd_of(v["var"][1])) if t == "cor" else (0.0, 0.0)
        sg = {"=": 0, "<=": 1, ">=": -1}[v["op"]]
        if r["art"] == 0:
            fz.append(f)
            r["j1"] = len(fz)
        rows.append((r, val, s1, s2, sg))
    m = len(rows)
    Fc = np.ascontiguousarray(np.vstack(fz) if fz else np.empty((0, Tn)), dtype=np.float64)   # (Spalten, Zeilen)
    # seit 1.7.0 im Kern (sl_scen_ep_solve): duale Aufgabe mit dem Optimierer (projizierter BFGS), Erfüllung,
    # effektive Anzahl
    q = np.empty(Tn)
    vmax, effn, code, _conv = _ext.slc_scen_ep_solve(
        Xc, Tn, K, Fc, len(fz), np.array([x[0]["art"] for x in rows], dtype=np.int32),
        np.array([x[0]["j1"] for x in rows], dtype=np.int32), np.array([x[0]["j2"] for x in rows], dtype=np.int32),
        np.array([x[0]["c1"] for x in rows], dtype=np.float64), np.array([x[0]["c2"] for x in rows], dtype=np.float64),
        np.array([x[1] for x in rows], dtype=np.float64), np.array([x[2] for x in rows], dtype=np.float64),
        np.array([x[3] for x in rows], dtype=np.float64), np.array([x[4] for x in rows], dtype=np.int32), p, 1, q,
        np.empty(m))
    # seit 1.7.0 (Regel 1 des Kerns): jede Annahme an ihrer eigenen Größe geprüft (bis 1.6.6 eine Schwelle nach der
    # größten Annahme), Zahl der verfehlten Bedingungen; Warnung, wenn die Lösung fast alles auf ein Szenario legt
    if code & 1:
        _sw.warn(chk_msg("c.m_gr", _fmt.sprintf("%.2e", vmax), code >> 2))
    if code & 2:
        _sw.warn(chk_msg("c.ep_effn", _fmt.sprintf("%.2f", effn)))
    # seit 1.7.0 im Kern (sl_scen_wstats): Zusammenfassung; Korrelation nachher, Varianz 0 als NA ohne die Rohwarnung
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


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["view_mean", "view_prob", "view_vol", "view_cor", "view_rank", "scenario_entropy_pooling"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_scenarios import _scen_frame  # noqa: E402
from ._gnu_scenarios import _NAN  # noqa: E402
from ._sze_scenarios import SimLevScenarios  # noqa: E402

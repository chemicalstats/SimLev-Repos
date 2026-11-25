"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/planning.R``).

- :func:`series_shift_return`  verschiebt historische Renditen auf eine eigene
  Renditeannahme (Streuung, Abhängigkeiten und Verlaufsmuster bleiben erhalten)
- :func:`bootstrap_pooled`     stationärer Block-Bootstrap über mehrere Länder
  (Anarkulova, Cederburg & O'Doherty 2022); liefert Pfade für
  ``withdrawal_simulation()``
- :func:`portfolio_returns`    Periodenrenditen von Kandidaten-Portfolios
- :func:`planning_goal`        dynamische Programmierung: welches Portfolio
  maximiert je Zeitpunkt und Vermögen die Wahrscheinlichkeit, ein Ziel zu
  erreichen (Das, Ostrov, Radhakrishnan & Srivastav 2020)
"""
from __future__ import annotations

import math
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from . import _lib as _sl
from ._r.rlist import RList
from ._r.stats_sort import _warn as _rwarn
from . import _dependence_core as _dcore
from ._signals_core import research_vec as _rvec
from ._r.rnum import r_sum
from .deep_analysis import _ext, _is_num_scalar, _sp, _to_date_days
from . import _ext as _cx
from ._util import _kal_ppy
from .svg import _AnaSvg, _ana_hline, _ana_legend, _ana_panel, _ana_ramp, _ana_rect, _ana_svg_done
from ._util import _num_col
from ._util import _dates as _u_dates, _message
from ._r.rnum import r_median
from .signals import _tsp_rv   # seit 1.6.7: übrige Rechnungen im Kern (research_vec op 62)
from ._pruefen import (chk_cols, chk_df, chk_int1, chk_max, chk_name1, chk_nofactor, chk_num1, chk_range_text,
                       chk_stop, chk_msg)
from ._pruefen import SL_MAX_GITTER, SL_MAX_JAHRE, SL_MAX_N, SL_MAX_TAGE, chk_jahre  # seit 1.6.4

__all__ = ["series_shift_return", "bootstrap_pooled", "portfolio_returns", "planning_goal", "SimLevGoalPlan"]

_NAN = NA_REAL   # R-NA_real_


def _numvals(x):
    """Werte und Namen eines numerischen Arguments (Skalar, Liste, Array, Series, dict)."""
    if isinstance(x, pd.Series):
        nm = None if isinstance(x.index, pd.RangeIndex) else [str(i) for i in x.index]
        return x.to_numpy(dtype=object), nm
    if isinstance(x, Mapping):
        return np.array(list(x.values()), dtype=object), [str(k) for k in x.keys()]
    return np.atleast_1d(np.asarray(x, dtype=object)).ravel(), None


def _all_num(a):
    return all(_is_num_scalar(e) for e in a)


def _as_num(a):
    return np.array([float(e) for e in a], dtype=np.float64)


# ═══════════════════════════════════════════════════════════════════════════
# series_shift_return
# ═══════════════════════════════════════════════════════════════════════════

def series_shift_return(data, columns, target, *, type=("returns", "prices"), ppy=None):  # noqa: A002 - R-Name
    """Historische Renditen auf eine Renditeannahme verschieben.

    Historische Mittelwerte sind für die Zukunft oft zu optimistisch (z. B. US-Aktien des 20. Jahrhunderts). Diese
    Funktion verschiebt die logarithmierten Renditen jeder Spalte um eine Konstante, so dass die geometrische
    Rendite der Historie der Annahme entspricht. Streuung der Log-Renditen, Schiefe, Abhängigkeiten und zeitliche
    Muster bleiben unverändert; ein anschließender ``bootstrap()`` zieht dann Pfade mit der gewünschten
    Renditeerwartung. Eingabe ist ein DataFrame mit Brutto-Renditen je Zeile oder mit Kursniveaus; zurück kommt
    derselbe DataFrame mit verschobenen Spalten.

    Args:
        data: DataFrame mit den Spalten aus ``columns``; die Spalte ``date`` (Klasse Date oder in Date
            umwandelbar) wird für den Standardwert von ``ppy`` und bei ``type = "prices"`` für die zeitliche
            Reihenfolge gebraucht (Zeilen müssen nicht sortiert sein, die Zeilenreihenfolge des Ergebnisses bleibt
            erhalten; ohne ``date`` gilt die Zeilenreihenfolge als Zeitfolge). Eine Matrix ist nicht zulässig.
        columns: Zeichenvektor mit den Namen der zu verschiebenden Spalten.
        target: Geometrische Zielrendite in Prozent p. a. (4 = 4 % p. a.): Skalar (gilt für alle ``columns``) oder
            benannter Vektor mit einem Eintrag je Spalte aus ``columns`` (z. B. ``{"us": 5, "eu": 5}``); fehlt
            eine Spalte, bricht die Funktion ab.
        type: Art der Spalten: ``"returns"`` (Standard; Brutto-Renditen je Zeile, z. B. 1.001 für +0,1 %, wie für
            ``bootstrap()``) oder ``"prices"`` (Kursniveaus; die Verschiebung wird dann als Trend über die Zeilen
            aufmultipliziert).
        ppy: Renditen (Zeilen) je Jahr. ``None`` (Standard): bei einem DataFrame mit ``date`` Anzahl der Renditen
            geteilt durch die Spanne von ``date`` in Jahren (Tage / 365.25), sonst 252.

    Eingaben (seit 1.6.4): ``data`` nur als Tabelle; ``columns`` nicht leere Namen von Zahlenspalten; ``target``
    endlich und > -100; ``ppy`` eine Zahl > 0.

    Returns:
        ``data`` mit angepassten Spalten. Attribut ``shift``: benannter Vektor der angewendeten Verschiebung je
        Spalte in Prozent p. a. (geometrisch; negativ = Rendite abgesenkt). Fehlende Werte werden bei der
        Mittelwertbildung ignoriert.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        d = pd.DataFrame({"date": pd.date_range("2000-01-01", periods=3650), "us": np.exp(rng.normal(3e-4, 0.01, 3650))})
        d2 = simlev.series_shift_return(d, "us", 4)
        print(np.prod(d2["us"]) ** (365.25 / 3650) - 1)   # etwa 0.04 = 4 % p. a.
    """
    W = _wd()
    fn = "series_shift_return"
    type = W._e3_choice(type, ("returns", "prices"), fn, "type")  # noqa: A001
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle, Spaltennamen, Zahlenspalten, target endlich > -100,
    # ppy > 0
    chk_df(data, fn, "data")
    columns = W._e3_names(columns, fn, "columns")
    names = [str(c) for c in data.columns]
    miss = [c for c in dict.fromkeys(columns) if c not in names]
    if miss:
        chk_stop("spalten", fn, ", ".join("'%s'" % m for m in miss))
    for k in columns:
        W._e3_numcol(data, k, fn)
    W._e3_datecol(data, fn)
    tv, tn = _numvals(target)
    if not _all_num(tv) or np.isnan(_as_num(tv)).any():
        chk_stop("ut2.target_zahlen", "series_shift_return")
    tv = _as_num(tv)
    if not (np.isfinite(tv) & (tv > -100)).all():
        chk_stop("e3.werte_bereich", fn, "target", chk_range_text(lo=-100, lo_open=True))
    ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True, null_ok=True)
    if len(tv) == 1 and tn is None:
        tg = {c: float(tv[0]) for c in columns}
    elif tn is None or [c for c in columns if c not in tn]:
        lst = columns if tn is None else [c for c in columns if c not in tn]
        chk_stop("rs.target_spalten", fn, ", ".join(lst))
    else:
        tg = {}
        for k, v in zip(tn, tv):
            tg.setdefault(k, float(v))
    n = len(data)
    dd = _to_date_days(data["date"], "series_shift_return: data$date") if "date" in names else None
    # seit 1.6.7 order() im Kern (research_vec op 58 Art 12; 1-basiert)
    from .dependence import _dep_rv
    o = _dep_rv(12, dd, [], n) if dd is not None else np.arange(1, n + 1)
    if type == "prices" and dd is not None:
        vals = ["NA" if math.isnan(v) else v for v in dd.tolist()]
        if len(set(vals)) < len(vals):
            chk_stop("rs.preise_doppelt", fn)
    # seit 1.6.5: Werte > 0, bei Renditen Median >= 0.5, mindestens 2 Kurse bzw. eine Datumsspanne > 0
    for k in columns:
        v = _num_col(data[k])
        v = v[~np.isnan(v)]
        if (v <= 0).any():
            chk_stop("b1.ssr_werte", fn, k, chk_msg("b1.ssr_brutto" if type == "returns" else "b1.ssr_kurse"))
        if type == "returns" and len(v) and r_median(v) < 0.5:
            chk_stop("b1.ssr_median", fn, k, chk_msg("b1.ssr_brutto"))
        if type == "prices" and len(v) < 2:
            chk_stop("b1.ssr_kurz", fn)
    span = None
    if dd is not None:
        okd = dd[~np.isnan(dd)]
        span = float(np.max(okd)) - float(np.min(okd)) if len(okd) else _NAN
    if ppy is None and dd is not None and not span > 0:
        chk_stop("b1.ssr_kurz", fn)
    # seit 1.6.5: n - 1 Abstände auch bei Renditen (bis 1.6.4 n Renditen auf n - 1 Abstände)
    # seit 1.6.7: ppy im Kern (sl_kal_ppy, (n - 1) / Spanne der vorhandenen Daten in Jahren)
    if ppy is None:
        ppy = float(_kal_ppy(dd, None, 3)) if dd is not None else 252.0
    ppy = float(ppy)
    out = data.copy()
    shift = {}
    oo = np.ascontiguousarray(np.asarray(o, dtype=np.int64)) if type == "prices" else None
    for k in columns:
        # seit 1.6.7 im Kern (core/slc_ret.cpp, sl_ret_shift): mittlere Log-Rendite (Renditen: Mittel der
        # Logarithmen; Kurse seit 1.6.5 aus erstem und letztem vorhandenen Kurs in Zeitfolge über ihren Abstand),
        # Verschiebung je Zeile bzw. als Trend nach Zeitfolge, shift = 100 expm1(delta ppy)
        v = np.ascontiguousarray(_num_col(data[k]), dtype=np.float64)
        res = np.empty(n)
        shift[k] = _cx.slc_ret_shift(v, 0 if type == "returns" else 1, oo, float(tg[k]), ppy, res)
        out[k] = res
    out.attrs["shift"] = pd.Series([shift[k] for k in dict.fromkeys(columns)], index=list(dict.fromkeys(columns)),
                                   dtype=np.float64)
    return out


# ═══════════════════════════════════════════════════════════════════════════
# Periodenrenditen
# ═══════════════════════════════════════════════════════════════════════════

def _period_gross(df, columns, frequency, fn=None, land=None):
    """Periodenrenditen (brutto) aus Kursreihen, ``.period_gross``; ``DataFrame`` Perioden x Spalten. Mit ``fn``
    (seit 1.6.4): Spalte ``date`` aufsteigend und ohne NA, sonst Meldung."""
    columns = [columns] if isinstance(columns, str) else list(columns)
    if fn is not None:   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert
        from .data_prep import _sl_sort_date
        df = _sl_sort_date(df, fn)
    d = _to_date_days(df["date"], "data$date")
    if fn is not None:
        _wd()._e3_dates_sorted(d, fn, land)
    n, nc = len(d), len(columns)
    X = np.empty((n, nc), order="F")
    for j, k in enumerate(columns):
        X[:, j] = _num_col(df[k])
    # seit 1.6.7 im Kern (core/slc_ret.cpp, sl_ret_period_gross): letzte Zeile je Kalenderperiode, Fortschreiben
    # (führende Lücken bleiben), Prüfung der Periodenkurse, Quotienten, Perioden über eine Lücke, vollständige Zeilen
    cap = max(n, 1)
    end = np.empty(cap, dtype=np.int64)
    G = np.empty(cap * max(nc, 1))
    lk = np.zeros(max(nc, 1), dtype=np.int64)
    # seit 1.6.7 keine Rendite über eine Nahtstelle der Episoden von regime_subset() (Hinweis)
    from .dependence import _sl_abschnitt, _sl_grenze
    grenze = _sl_grenze(_sl_abschnitt(df))
    ne, nr, code, bc, br, gn, gf = _cx.slc_ret_period_gross(
        np.ascontiguousarray(d, dtype=np.float64), ("month", "quarter", "year").index(frequency) + 2,
        np.ascontiguousarray(X.ravel(order="F")), nc, end, G, lk[:nc], grenze)
    de = np.asarray(d, dtype=np.float64)[end[:ne] - 1]
    fnm = fn if fn is not None else "portfolio_returns"
    # seit 1.6.5: verwendete Periodenkurse endlich und > 0, sonst Fehler mit Spalte und Datum
    if code == 1:
        chk_stop("b1.niveau", fnm, columns[bc - 1], _fmt_days(de[[br - 1]])[0])
    # seit 1.6.5: Rendite über eine fehlende Periode entfällt, mit Hinweis
    if gf > 0:
        ds = _fmt_days(de[[gf - 1, gf]])
        _message(chk_msg("b1.periode_luecke", fnm, int(gn), "" if land is None else " im Datensatz '%s'" % land,
                         ds[0], ds[1]))
    # seit 1.6.7 Lückenregel: Renditen in und aus Perioden ohne eigenen Kurs entfallen (Hinweis je Spalte); angebrochene
    # Randperioden wie bisher mit Hinweis (R .period_gross)
    wo = "" if land is None else " im Datensatz '%s'" % land
    for j in range(nc):
        if lk[j] > 0:
            _message(chk_msg("kal.luecke_periode", fnm, columns[j], wo, int(lk[j])))
    d0 = np.asarray(d, dtype=np.float64)
    if de.size >= 3 and np.isfinite(de).all() and np.isfinite(d0[0]):
        sp = np.diff(de)
        h = float(np.sum(sp)) / sp.size / 2
        if de[0] - d0[0] >= h:
            _message(chk_msg("kal.rand_erste", fnm, _fmt_days(de[[0]])[0], wo))
        if sp[-1] < h:
            _message(chk_msg("kal.rand_letzte", fnm, _fmt_days(de[[-1]])[0], wo))
    return pd.DataFrame(G[:nr * nc].reshape((nr, nc), order="F").copy(), columns=columns)


def _fmt_days(days):
    """Tage seit 1970 als Text "JJJJ-MM-TT" (wie R format(Date))."""
    return [str(s) for s in _fmt.format_date(_u_dates(np.asarray(days, dtype=np.float64)))]


def _wd():
    """Modul ``withdrawal`` (Eingabeprüfung Entnahme und Planung, spät geladen)."""
    from . import withdrawal
    return withdrawal


def _wd_ppy(frequency):
    """Perioden je Jahr (``withdrawal._wd_ppy``, spät geladen)."""
    return _ext("withdrawal", "_wd_ppy")(frequency)


def _paths_class():
    """Klasse ``withdrawal.WithdrawalPaths`` (R-Klasse ``withdrawal_paths``) für :func:`bootstrap_pooled`, spät geladen.
    Seit 1.6.3 ohne die Rückfälle auf eine eigene Klasse ``WithdrawalPathsPB`` (nie erreicht)."""
    return _ext("withdrawal", "WithdrawalPaths")


def bootstrap_pooled(datasets, columns, *, weights=None, inflation=None, frequency=("year", "quarter", "month"),
                     n=1000, years=30, L=None, country_weights=None, target=None, seed=None, periods=None):
    """Länder-Bootstrap für lange Horizonte.

    Stationärer Block-Bootstrap über mehrere Länder: Jeder Block stammt aus einem zufällig gezogenen Land
    (Standard: gleich wahrscheinlich) und beginnt an einer zufälligen Stelle seiner Historie; Blockgrenzen sind
    geometrisch verteilt (Politis & Romano 1994). Innerhalb eines Blocks bleiben alle Spalten eines Landes
    gemeinsam (Aktien, Anleihen, Inflation). So gehen auch Märkte mit schlechten Phasen (Kriege, Hyperinflation,
    lange Baissen) in die Planung ein - US-Daten allein überschätzen langfristige Renditen (Anarkulova, Cederburg
    & O'Doherty 2022).

    Args:
        datasets: Benannte Liste von DataFrames (Name = Land), jeweils mit Spalte ``date`` (Klasse Date oder
            umwandelbar), den Kursspalten aus ``columns`` (Total-Return-Niveaus, keine Renditen) und ggf. der
            Preisindex-Spalte aus ``inflation``. Jedes Land braucht mindestens 2 vollständige Periodenrenditen.
        columns: Zeichenvektor der Kursspalten (in allen Ländern gleich benannt).
        weights: Vektor der Portfolio-Gewichte (>= 0) mit einem Eintrag je Spalte aus ``columns``: benannt mit
            genau diesen Spaltennamen oder unbenannt in der Reihenfolge von ``columns`` (wird auf Summe 1
            normiert; Rebalancing auf die Gewichte in jeder Periode). ``None`` (Standard) = gleiche Gewichte. Die
            Portfoliorendite ist die Renditequelle für ``withdrawal_simulation()``.
        inflation: ``None`` (Standard; keine Inflation, Faktor 1) oder Name einer Preisindex-Spalte (Niveau, z. B.
            CPI), die in allen Ländern vorhanden ist. Sie wird im selben Block wie die Kurse gezogen.
        frequency: Periodenlänge: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``.
        n: Anzahl simulierter Pfade (Standard 1000).
            Seit 1.6.4 höchstens 10^8.
        years: Länge jedes Pfads in Jahren (Standard 30); ergibt ``years`` x Perioden je Jahr (1, 4 bzw. 12)
            Perioden. Seit 1.6.4 eine ganze Zahl von 1 bis 100, auch bei ``"quarter"`` und ``"month"`` (vorher jede Zahl,
            die ganze Perioden ergab).
        periods: Seit 1.6.5: Pfadlänge in Perioden der gewählten ``frequency`` (ganze Zahl von 1 bis 100 x Perioden je
            Jahr) statt ``years``; erlaubt Längen, die keine ganzen Jahre sind (z. B. 30 Monate). ``years`` muss dann
            beim Standard 30 bleiben, sonst Fehler. ``None`` (Standard) = ``years`` gilt.
        L: Mittlere Blocklänge in Perioden der gewählten ``frequency`` (Blocklänge = 1 + geometrisch verteilte
            Zahl mit Mittel ``L`` - 1). ``None`` (Standard) = 10 Jahre, also 10 Jahre, 40 Quartale bzw. 120
            Monate. Seit 1.6.4 höchstens 100 Jahre (100 Jahre, 400 Quartale bzw. 1200 Monate).
        country_weights: Numerischer Vektor der Ziehungswahrscheinlichkeiten je Land in der Reihenfolge von
            ``datasets`` (wird auf Summe 1 normiert). ``None`` (Standard) = alle Länder gleich wahrscheinlich.
            Gezogen wird je Block zuerst ein Land, dann eine Startzeile darin; ohne Angabe liefert daher ein Land
            mit kurzer Historie so viele Perioden wie eines mit langer. Anarkulova, Cederburg und O'Doherty ziehen
            aus allen Länder-Perioden (lange Historien zählen mehr); das bildet ``country_weights`` proportional zur
            Zahl der Perioden je Land nach.
        target: Optional Renditeannahmen in Prozent p. a. (geometrisch): Skalar für alle ``columns`` oder
            benannter Vektor je Spalte. Die Verschiebung wird für alle Länder gleich angewendet (wie
            ``series_shift_return()``); seit 1.7.0 so, dass die erwartete Log-Rendite der Ziehung das Ziel trifft
            (Mittel je Land, gewichtet mit den Ziehungswahrscheinlichkeiten der Länder; bis 1.6.6 das Mittel aller
            Zeilen, das bei ungleich langen Historien oder mit ``country_weights`` das Ziel verfehlte). ``None``
            (Standard) = historische Renditen.
            Benannt auch für die Spalte aus inflation (seit 1.6.4 dokumentiert).
        seed: Startwert der Ziehung (Standard ``None``). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
            Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau
            einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte
            Aufrufe liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Eingaben (seit 1.6.4): je Land eine Tabelle mit aufsteigender Spalte ``date`` ohne NA und den Zahlenspalten
    aus ``columns`` (und ``inflation``); ``n`` ganze Zahl >= 1; ``years`` ganze Zahl von 1 bis 100; ``L``
    >= 1 und höchstens 100 Jahre in Perioden; ``country_weights`` je Land >= 0 mit Summe > 0, benannt nach den Ländern zugeordnet; ``target``
    endlich > -100, benannt nur mit Spalten aus ``columns`` (bzw. ``inflation``).

    Returns:
        Objekt der Klasse ``withdrawal_paths`` (Liste) mit ``returns`` (Matrix Perioden x Pfade der
        Brutto-Portfoliorenditen), ``inflation`` (Matrix gleicher Form, Brutto-Inflation je Periode; ohne
        ``inflation`` überall 1), ``frequency``, ``source = "pooled_bootstrap"``, ``historical = False``,
        ``cape``, ``base_rate``, ``start_dates``, ``weights`` (alle ``None``) sowie den zusätzlichen Elementen
        ``assets`` (benannte Liste der Brutto-Renditematrizen je Spalte aus ``columns``), ``countries``
        (Zeichenmatrix Perioden x Pfade: gezogenes Land) und ``country_names``.

    Details:
        Die Kursreihen jedes Landes werden zuerst auf Periodenrenditen der gewählten ``frequency`` verdichtet
        (Wert am letzten Datum jeder Kalenderperiode; eine unvollständige letzte Periode zählt mit; nur Perioden
        ohne fehlende Werte). Ein Block beginnt an einer zufälligen Periode und läuft am Ende der Landeshistorie
        zyklisch am Anfang weiter. Das Ergebnis ist ein ``withdrawal_paths``-Objekt und kann direkt an
        ``withdrawal_simulation()``, ``withdrawal_max_rate()`` oder ``withdrawal_perfect_rate()`` übergeben
        werden.

    Literatur:
        Anarkulova, A., Cederburg, S. & O'Doherty, M. S. (2022), Stocks for the long run? Evidence from a broad
        sample of developed markets, Journal of Financial Economics 143(1), 409-433.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        def land(mu):
            return pd.DataFrame({"date": pd.date_range("1950-12-31", periods=70, freq="YE"),
                                 "aktien": 100 * np.cumprod(np.exp(rng.normal(mu, 0.18, 70))),
                                 "anleihen": 100 * np.cumprod(np.exp(rng.normal(0.02, 0.06, 70))),
                                 "cpi": 100 * np.cumprod(np.exp(rng.normal(0.025, 0.02, 70)))})
        pb = simlev.bootstrap_pooled({"de": land(0.05), "us": land(0.07)}, ["aktien", "anleihen"],
                                     weights={"aktien": 0.6, "anleihen": 0.4}, inflation="cpi", n=200, years=30, L=5, seed=1)
        print(pb["returns"].shape)   # 30 Jahre x 200 Pfade
    """
    W = _wd()
    fn = "bootstrap_pooled"
    frequency = W._e3_choice(frequency, ("year", "quarter", "month"), fn, "frequency")
    if not isinstance(datasets, Mapping) or not datasets or any(str(k) == "" for k in datasets.keys()):
        chk_stop("ut2.datasets", fn)
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): je Land eine Tabelle mit date und den Spalten, Anzahlen,
    # Blocklänge, Ländergewichte, Renditeannahmen
    columns = W._e3_names(columns, fn, "columns")
    chk_nofactor(inflation, fn, "inflation")
    inflation = chk_name1(inflation, fn, "inflation", null_ok=True)
    xc = columns + ([inflation] if inflation is not None else [])
    for k, df in datasets.items():
        chk_df(df, fn, "datasets[['%s']]" % k)
        nms = [str(c) for c in df.columns] if isinstance(df, pd.DataFrame) else list(df.names)
        miss = [c for c in dict.fromkeys(["date"] + xc) if c not in nms]
        if miss:
            chk_stop("e3.spalten_land", fn, ", ".join("'%s'" % c for c in miss), str(k))
        for cl in xc:
            W._e3_numcol(df, cl, fn)
        W._e3_datecol(df, fn)
    ppy = _wd_ppy(frequency)
    n = chk_int1(n, fn, "n", lo=1)
    chk_max(n, SL_MAX_N, fn, "n")                # seit 1.6.4
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (vorher
    # Baustein e3.jahre_perioden: jede Zahl > 0, die ganze Perioden ergab)
    years = chk_jahre(years, fn, "years")
    # seit 1.6.5: Pfadlänge wahlweise in Perioden von frequency (periods; years dann nur 30)
    periods = W._chk_periods(years, periods, fn, ppy=ppy)
    L = chk_num1(L, fn, "L", lo=1, null_ok=True)
    if L is not None:
        chk_max(L, SL_MAX_JAHRE * ppy, fn, "L")  # seit 1.6.4 höchstens 100 Jahre in Perioden
    if country_weights is not None:
        nc0 = len(datasets)
        cwv, cwn = _numvals(country_weights)
        if not (len(cwv) == nc0 and _all_num(cwv) and np.isfinite(_as_num(cwv)).all() and (_as_num(cwv) >= 0).all()
                and r_sum(_as_num(cwv)) > 0):
            chk_stop("e3.gewichte", fn, "country_weights", "Land aus datasets (%d)" % nc0)
        cwv = _as_num(cwv)
        if cwn is not None:                                  # benannt: nach den Namen der Länder (wie weights)
            dn = [str(k) for k in datasets.keys()]
            if len(set(cwn)) != len(cwn) or set(cwn) != set(dn):
                chk_stop("e3.namen_passen", fn, "country_weights", "datasets")
            cwv = np.array([cwv[cwn.index(k)] for k in dn], dtype=np.float64)
        country_weights = cwv
    if target is not None:
        tv0, tn0 = _numvals(target)
        if not len(tv0) or not _all_num(tv0):
            chk_stop("zahlen", fn, "target")
        tv0 = _as_num(tv0)
        if not (np.isfinite(tv0) & (tv0 > -100)).all():
            chk_stop("e3.werte_bereich", fn, "target", chk_range_text(lo=-100, lo_open=True))
        if (len(tv0) != 1) if tn0 is None else (len(set(tn0)) != len(tn0) or any(k not in xc for k in tn0)):
            chk_stop("e3.ziel", fn)
    if weights is not None:
        wv, wn = _numvals(weights)
        if (not _all_num(wv) or len(wv) != len(columns) or np.isnan(_as_num(wv)).any() or (_as_num(wv) < 0).any()
                or r_sum(_as_num(wv)) <= 0):
            chk_stop("e3.gewichte", fn, "weights", "Spalte aus columns (%d)" % len(columns))
        wv = _as_num(wv)
        if wn is None:
            wn = list(columns)
        elif set(wn) != set(columns):
            chk_stop("rs.weights_namen", fn, ", ".join(wn), ", ".join(columns))
        weights = (wn, wv)
    cols = columns + ([inflation] if inflation is not None else [])
    ctry_names = [str(k) for k in datasets.keys()]
    G = [np.array(_period_gross(df, cols, frequency, fn, str(k)).to_numpy(dtype=np.float64)) for k, df in datasets.items()]
    if any(g.shape[0] < 2 for g in G):
        chk_stop("rs.land_kurz", fn)
    ci = {c: i for i, c in reversed(list(enumerate(cols)))}
    Gall = np.asfortranarray(np.vstack(G))                        # alle Länder untereinander
    if target is not None:
        tv, tn = _numvals(target)
        tv = _as_num(tv)
        if len(tv) == 1 and tn is None:
            tg = [(c, float(tv[0])) for c in columns]
        else:
            tg = list(zip(tn, tv.tolist())) if tn is not None else []
        # seit 1.6.7 im Kern (sl_ret_target, Regel 1): Verschiebung um log1p(target / 100) / ppy - erwartete
        # Log-Rendite der Ziehung (Mittel je Land mit den Ziehungsgewichten; bis 1.6.6 Mittel aller Zeilen)
        lens = np.array([len(g_) for g_ in G], dtype=np.int64)
        cwv = None if country_weights is None else np.ascontiguousarray(np.asarray(country_weights, dtype=np.float64).ravel())
        for k, t in tg:
            g = np.ascontiguousarray(Gall[:, ci[k]])
            _cx.slc_ret_target(g, float(t), float(ppy), lens, cwv)
            Gall[:, ci[k]] = g
    # seit 1.6.7 im Kern (research_vec op 62 Art 4): L (Standard 10 ppy), Pfadlänge, Ländergewichte / Summe
    nc = len(G)
    lp = _tsp_rv(4, [] if country_weights is None else np.asarray(country_weights, dtype=np.float64).ravel(),
                 [nc, years, ppy, math.nan if periods is None else periods, math.nan if L is None else L], nc + 2)
    L = float(lp[0])
    nper = int(lp[1])
    cw = np.array(lp[2:])
    nrs = [g.shape[0] for g in G]

    # seit 1.6.5 im Kern (sl_pooled_draw): je Pfad und Block Land (Gewichte cw), Länge
    # 1 + rgeom(1 / L) und Startzeile, dieselben Züge in derselben Reihenfolge wie bis 1.6.4 die Schleife hier
    ctry, row = _sl.pooled_draw(nrs, cw, L, nper, int(n), stream=_sl.main_stream(seed, "bootstrap_pooled"))  # Hauptstrom
    off = np.concatenate([[0], np.cumsum(nrs)])[:nc].astype(np.int64)
    # seit 1.6.7 im Kern (sl_ret_pooled): Zeile off[Land] + Zeile je Periode und Pfad, Mischung mit w / sum(w) (ohne
    # weights gleich) als Summe von links
    shp = np.shape(ctry)
    land = np.ascontiguousarray(np.asarray(ctry, dtype=np.float64).ravel())
    N, ntot, ncol = land.size, Gall.shape[0], Gall.shape[1]
    wn, wv = (list(columns), None) if weights is None else weights
    Aall = np.empty(N * ncol)
    Rp = np.empty(N)
    _cx.slc_ret_pooled(np.ascontiguousarray(Gall.ravel(order="F")), ntot, land,
                       np.ascontiguousarray(np.asarray(row, dtype=np.float64).ravel()), off,
                       np.asarray([ci[k] + 1 for k in wn], dtype=np.int32),
                       None if wv is None else np.ascontiguousarray(wv, dtype=np.float64), Aall, Rp)
    A = {k: Aall[N * j:N * (j + 1)].reshape(shp).reshape(nper, int(n)) for k, j in ((c, ci[c]) for c in dict.fromkeys(cols))}
    Rp = Rp.reshape(shp).reshape(nper, int(n))
    Inf_m = A[inflation] if inflation is not None else np.ones((nper, int(n)))
    # Länder je Periode und Pfad als Namen (seit 1.6.3 über die Codes, dieselben Textobjekte, ohne Schleife je Zelle)
    cmat = np.array(ctry_names, dtype=object)[ctry - 1]
    cls = _paths_class()
    return cls([("returns", Rp), ("inflation", Inf_m), ("cape", None), ("base_rate", None), ("frequency", frequency),
                ("historical", False), ("start_dates", None), ("weights", None), ("source", "pooled_bootstrap"),
                ("assets", {k: A[k] for k in columns}), ("countries", cmat), ("country_names", ctry_names)])


# ═══════════════════════════════════════════════════════════════════════════
# portfolio_returns
# ═══════════════════════════════════════════════════════════════════════════

def portfolio_returns(data, candidates, *, frequency=("year", "quarter", "month")):
    """Periodenrenditen von Kandidaten-Portfolios (feste Gewichte, Rebalancing je Periode).

    Berechnet aus Kursreihen die Brutto-Periodenrenditen mehrerer Kandidaten-Portfolios mit festen Gewichten
    (Rebalancing auf die Gewichte zu Beginn jeder Periode). Eingabe ist ein DataFrame mit Spalte ``date`` (Klasse
    Date) und Kursspalten (Niveaus, keine Renditen); Periodenwerte sind die Kurse am letzten Datum jeder
    Kalenderperiode (fehlende Kurse werden fortgeschrieben, eine unvollständige letzte Periode zählt mit). Das
    Ergebnis dient als Szenario-Stichprobe für ``planning_goal()``.

    Args:
        data: DataFrame mit Spalte ``date`` und allen in ``candidates`` genannten Kursspalten (Niveaus).
        candidates: Liste von benannten Gewichtsvektoren (Namen = Kursspalten; je Kandidat auf Summe 1 normiert),
            z. B. aus ``lapply(seq(0, 1, 0.1), function(a) {"aktien": a, "anleihen": 1 - a})``. Die Listennamen
            werden Spaltennamen des Ergebnisses; ohne Namen ``"P1"``, ``"P2"``, ...
        frequency: Periodenlänge und Rebalancing-Rhythmus: ``"year"`` (Standard), ``"quarter"`` oder ``"month"``.

    Eingaben (seit 1.6.4): ``data`` nur als Tabelle mit aufsteigender Spalte ``date`` ohne NA; ``candidates``
    nicht leer, je Kandidat benannte Gewichte (Namen = Zahlenspalten), endlich mit Summe > 0 (einzelne negative
    Gewichte erlaubt).

    Returns:
        Numerische Matrix Perioden x Kandidaten mit Brutto-Renditen (z. B. 1.05 = +5 %); nur Perioden, in denen
        alle beteiligten Kursspalten Werte haben.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 3650
        d = pd.DataFrame({"date": pd.date_range("2010-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["anleihen"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.002, n))
        cand = {"a20": {"aktien": 0.2, "anleihen": 0.8}, "a60": {"aktien": 0.6, "anleihen": 0.4}}
        print(simlev.portfolio_returns(d, cand)[:3])
    """
    W = _wd()
    fn = "portfolio_returns"
    frequency = W._e3_choice(frequency, ("year", "quarter", "month"), fn, "frequency")
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): Tabelle; Kandidaten als benannte Gewichtsvektoren mit endlichen
    # Werten und positiver Summe (einzelne negative Gewichte bleiben erlaubt); Spalten vorhanden und numerisch
    chk_df(data, fn, "data")
    if isinstance(candidates, Mapping):
        cnames = [str(k) for k in candidates.keys()]
        cands = list(candidates.values())
    elif isinstance(candidates, (list, tuple)):
        cands = list(candidates)
        cnames = ["P%d" % (i + 1) for i in range(len(cands))]
    else:
        cands = []
    ws = []
    for w in cands:
        wv, wn = _numvals(w) if isinstance(w, (Mapping, pd.Series)) else (None, None)
        if wn is None or not len(wv) or not _all_num(wv) or not all(isinstance(k, str) and k != "" for k in wn):
            ws = []
            break
        ws.append((wn, _as_num(wv)))
    if not ws:
        chk_stop("e3.kandidaten", fn)
    for (wn, wv), cnm in zip(ws, cnames):
        if not np.isfinite(wv).all() or r_sum(wv) <= 0:
            chk_stop("e3.kandidat_summe", fn, cnm)
    a = list(dict.fromkeys(k for wn, _ in ws for k in (wn or [])))
    chk_cols(data, ["date"] + a, fn)
    for k in a:
        W._e3_numcol(data, k, fn)
    W._e3_datecol(data, fn)
    G = _period_gross(data, a, frequency, fn)
    Gm = np.asfortranarray(G.to_numpy(dtype=np.float64))
    # seit 1.6.7 im Kern (sl_ret_portfolio): je Kandidat G[, names(w)] %m% (w / sum(w))
    nr = Gm.shape[0]
    M = np.empty(nr * len(ws))
    _cx.slc_ret_portfolio(np.ascontiguousarray(Gm.ravel(order="F")), nr, len(a),
                          np.asarray([len(wn) for wn, _ in ws], dtype=np.int64),
                          np.asarray([a.index(k) + 1 for wn, _ in ws for k in wn], dtype=np.int32),
                          np.ascontiguousarray(np.concatenate([np.asarray(wv, dtype=np.float64) for _, wv in ws])), M)
    return pd.DataFrame(M.reshape((nr, len(ws)), order="F"), columns=cnames)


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
    (``qnorm`` der Wahrscheinlichkeit) interpoliert; in der letzten Periode wird die 0/1-Zielbedingung exakt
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
        ``start_value`` sind zusätzlich exakte Rasterpunkte. Fällt das Vermögen nach einer Zahlung auf 0 oder
        darunter, gilt der Pfad als gescheitert. Bei Gleichstand (Unterschied unter 1e-9) wählt die Politik den
        Kandidaten mit der geringsten Streuung der Log-Renditen. Die Vorwärtssimulation wendet die Politik auf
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
    # Raster und Rangfolge im Kern (core/research_core_impl.h, goal_grid; bis 1.6.6 hier): Ziel und Startwert als
    # exakte Rasterpunkte, seit 1.6.5 ohne Rasterpunkte relativ näher als 1e-12 daneben
    ngr = int(math.ceil(n_grid))
    # seit 1.6.7 mit den Zahlungen: folgt einer Einzahlung später eine Entnahme, reicht das Raster bis 20 max(goal,
    # start, Summe der Entnahmen) und über ihm gilt der Wert am oberen Rand (bis 1.6.6 1); letzter Wert: 1 = weniger
    # als 100 Szenariozeilen
    gg = _rvec(46, np.concatenate((np.ravel(R, order="F"), cf)), [S, K, start_value, goal, ngr, 0, horizon],
               3 + ngr + 2 + K + 1)
    wmin, wmax, ng = float(gg[0]), float(gg[1]), int(gg[2])
    grid = np.array(gg[3:3 + ng], dtype=np.float64)
    risk_rank = gg[3 + ngr + 2:3 + ngr + 2 + K]
    if gg[-1] == 1:
        _sw.warn(chk_msg("m.goal_zeilen", S))

    # Rückwärtsrekursion im Kern (core/research_core_impl.h, goal_dp; bis 1.4.3 hier in Python); Gleichstand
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
                                                       _sl.main_stream(seed, "planning_goal"))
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

    Zeichnet wie Julia mit den Bausteinen der Analysegrafiken aus svg.py (``_AnaSvg``, ``_ana_panel``,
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
    if sv > 0:   # seit 1.6.7: Startwert als Marke
        _ana_hline(s, p, math.log10(sv), col="#555555", dash="2,3")
    _ana_legend(s, p, cands, pal, x=800.0, y=50.0, box=True)
    ch = [int(P[t, q]) for t in range(H) for q in range(nq)]
    data = {"policy": pd.DataFrame({"period": np.array([t + 1 for t in range(H) for _ in range(nq)], dtype=np.int64),
                                    "wealth": np.array([gk[q] for _ in range(H) for q in range(nq)], dtype=np.float64),
                                    "choice": np.array(ch, dtype=np.int64),
                                    "candidate": [cands[min(max(c, 1), K) - 1] for c in ch]})}
    return _ana_svg_done(s), data


def _goal_keep(g, goal, start_value):
    """Gezeichnete Gitterwerte (seit 1.6.7, im Kern research_vec op 55 Art 13): von min(goal / 20, start_value / 2)
    bis max(3 goal, 2 start_value), bei goal <= 0 am Startwert (start_value / 20 bis 3 start_value); nur Werte > 0;
    ohne Wert im Ausschnitt alle > 0."""
    gv = np.ascontiguousarray(np.asarray(g, dtype=np.float64))
    o = np.empty(gv.size)
    _cx.research_vec(55, gv, np.array([13.0, float(gv.size), float(goal), float(start_value)]), o)
    return [i for i, v in enumerate(o.tolist()) if v == 1]


def _goal_grid(x):
    """Vermögensgitter als Zahlen (``DA._f64(x$grid)``)."""
    return [float(v) for v in np.atleast_1d(x["grid"]).tolist()]   # grid ist float64 (planning_goal)


# plot.SimLevGoalPlan (SVG, ``SimLevPlot``) wie Julias ``_plot_method(_plot_goalplan, "SimLevGoalPlan")``
from .svg import _plot_method  # noqa: E402

SimLevGoalPlan.plot = _plot_method(_plot_goalplan, "SimLevGoalPlan")


from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), __all__ + ["_period_gross"])

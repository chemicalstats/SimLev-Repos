"""Renditeannahmen, Länder-Bootstrap und Zielplanung (Gegenstück zu ``r/R/boo_planning.R``).

- :func:`bootstrap_pooled`     stationärer Block-Bootstrap über mehrere Länder
  (Anarkulova, Cederburg & O'Doherty 2022); liefert Pfade für
  ``withdrawal_simulation()``

Diese Datei enthält:
  _wd_ppy()  Perioden je Jahr (``_ent_withdrawal._wd_ppy``, spät geladen).
  _paths_class()
Hüllen im Modul simlev._ext: src/_ext_gre.cpp (slc_ret_pooled, slc_ret_target); Rechnung in slc_gre_ret.cpp,
  slc_gre_ret.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _gzu_lib as _sl_gzu
from ._r.rnum import r_sum
from ._gnu_util import _ext
from . import _ext as _cx
from ._ipr_pruefen import chk_df, chk_int1, chk_max, chk_name1, chk_nofactor, chk_num1, chk_range_text, chk_stop
from ._ipr_pruefen import SL_MAX_JAHRE, SL_MAX_N, chk_jahre  # seit 1.6.4

__all__ = ["bootstrap_pooled"]


def _wd_ppy(frequency):
    """Perioden je Jahr (``_ent_withdrawal._wd_ppy``, spät geladen)."""
    return _ext("_ent_withdrawal", "_wd_ppy")(frequency)


def _paths_class():
    """Klasse ``_ent_withdrawal.WithdrawalPaths`` (R-Klasse ``withdrawal_paths``) für :func:`bootstrap_pooled`, spät geladen.
    Seit 1.6.3 ohne die Rückfälle auf eine eigene Klasse ``WithdrawalPathsPB`` (nie erreicht)."""
    return _ext("_ent_withdrawal", "WithdrawalPaths")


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
    from . import _ent_withdrawal as W_ent, _ipr_pruefen as W_ipr, _kon_withdrawal as W_kon
    fn = "bootstrap_pooled"
    frequency = W_ipr._e3_choice(frequency, ("year", "quarter", "month"), fn, "frequency")
    if not isinstance(datasets, Mapping) or not datasets or any(str(k) == "" for k in datasets.keys()):
        chk_stop("ut2.datasets", fn)
    # Eingaben vor der Rechnung prüfen (seit 1.6.4): je Land eine Tabelle mit date und den Spalten, Anzahlen,
    # Blocklänge, Ländergewichte, Renditeannahmen
    columns = W_kon._e3_names(columns, fn, "columns")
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
            W_kon._e3_numcol(df, cl, fn)
        W_kon._e3_datecol(df, fn)
    ppy = _wd_ppy(frequency)
    n = chk_int1(n, fn, "n", lo=1)
    chk_max(n, SL_MAX_N, fn, "n")                # seit 1.6.4
    # seit 1.6.4 ganze Jahre von 1 bis 100, auch bei frequency "quarter"/"month" (vorher
    # Baustein e3.jahre_perioden: jede Zahl > 0, die ganze Perioden ergab)
    years = chk_jahre(years, fn, "years")
    # seit 1.6.5: Pfadlänge wahlweise in Perioden von frequency (periods; years dann nur 30)
    periods = W_ent._chk_periods(years, periods, fn, ppy=ppy)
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
        # seit 1.7.0 im Kern (sl_ret_target, Regel 1): Verschiebung um log1p(target / 100) / ppy - erwartete
        # Log-Rendite der Ziehung (Mittel je Land mit den Ziehungsgewichten; bis 1.6.6 Mittel aller Zeilen)
        lens = np.array([len(g_) for g_ in G], dtype=np.int64)
        cwv = None if country_weights is None else np.ascontiguousarray(np.asarray(country_weights, dtype=np.float64).ravel())
        for k, t in tg:
            g = np.ascontiguousarray(Gall[:, ci[k]])
            _cx.slc_ret_target(g, float(t), float(ppy), lens, cwv)
            Gall[:, ci[k]] = g
    # seit 1.7.0 im Kern (boo_pooled_setup): L (Standard 10 ppy), Pfadlänge, Ländergewichte / Summe
    nc = len(G)
    lp = np.empty(int(nc + 2))
    _cx.boo_pooled_setup(np.ascontiguousarray(np.asarray([] if country_weights is None else
                                                         np.asarray(country_weights, dtype=np.float64).ravel(),
                                                         dtype=np.float64).ravel()),
                         float(nc), float(years), float(ppy), float(math.nan if periods is None else periods),
                         float(math.nan if L is None else L), lp)
    L = float(lp[0])
    nper = int(lp[1])
    cw = np.array(lp[2:])
    nrs = [g.shape[0] for g in G]

    # seit 1.6.5 im Kern (sl_pooled_draw): je Pfad und Block Land (Gewichte cw), Länge
    # 1 + rgeom(1 / L) und Startzeile, dieselben Züge in derselben Reihenfolge wie bis 1.6.4 die Schleife hier
    ctry, row = _sl_gzu.pooled_draw(nrs, cw, L, nper, int(n), stream=_sl_gzu.main_stream(seed, "bootstrap_pooled"))  # Hauptstrom
    off = np.concatenate([[0], np.cumsum(nrs)])[:nc].astype(np.int64)
    # seit 1.7.0 im Kern (sl_ret_pooled): Zeile off[Land] + Zeile je Periode und Pfad, Mischung mit w / sum(w) (ohne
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


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["bootstrap_pooled"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_planning import _period_gross  # noqa: E402
from ._kon_planning import _numvals, _all_num, _as_num  # noqa: E402

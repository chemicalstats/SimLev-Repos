"""Signal-Analyse, statistische Tests und Heatmaps (Gegenstück zu ``r/R/ueb_analysis_tests.R``).

- :func:`sharpe_test`      Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008:
  HAC-Delta-Methode oder Block-Bootstrap)
- :func:`overfit_reality_check`    White (2000) Reality Check und Hansen (2005) SPA
- :func:`sharpe_min_track_record` Mindestlänge einer Historie für eine Sharpe-Aussage
  (Bailey & López de Prado 2012)

Diese Datei enthält:
  _is_num_vector()  ``is.numeric(x) && is.null(dim(x))``: Zahl, 1-D-Array, Liste von Zahlen, Series.
  _ret_from()  Periodenrenditen aus Ergebnis, data.frame oder Vektor (``.ret_from``).
  _bench_ok()
  _main_stream()  Hauptstrom (``fn`` für die Meldung eines ungültigen ``seed``).
  _ppy_default()
  SimLevRealityCheck()  Ergebnis von :func:`overfit_reality_check` (R-Klasse ``SimLevRealityCheck``).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from . import _gzu_lib
from . import _ext as _cext
from ._r.rlist import RList
from ._aus_deep_analysis import _da_deflate, _da_series
from ._ind_deep_analysis import _message, _sp
from ._gnu_util import _dates
from ._ind_util import _is_num_scalar
from ._gnu_util import _days, _ext
from ._ipr_pruefen import _match_arg
from ._ueb_util import _kal_period_last
from ._ipr_pruefen import _e5_choice  # seit 1.6.4
from ._ipr_pruefen import chk_int1, chk_max, chk_msg, chk_num1, chk_scalar, chk_stop  # seit 1.6.4
from ._ipr_pruefen import SL_MAX_N  # seit 1.6.4

__all__ = ["sharpe_test", "overfit_reality_check", "sharpe_min_track_record", "SimLevRealityCheck"]


def _is_num_vector(x):
    """``is.numeric(x) && is.null(dim(x))``: Zahl, 1-D-Array, Liste von Zahlen, Series."""
    if _is_num_scalar(x):
        return True
    if isinstance(x, pd.Series):
        return x.dtype.kind in "iuf"
    if isinstance(x, np.ndarray):
        return x.ndim == 1 and x.dtype.kind in "iuf"
    if isinstance(x, (list, tuple)):
        return all(_is_num_scalar(e) for e in x)
    return False


def _ret_from(x, frequency, inflation=None):
    """Periodenrenditen aus Ergebnis, data.frame oder Vektor (``.ret_from``).

    Liefert dict ``r`` (Renditen) und ``date`` (``datetime64[D]``-Enddaten oder ``None``).
    """
    if _is_num_vector(x):
        return {"r": _num_vec(x), "date": None}
    s = _da_series(x, "x")
    if inflation is not None:
        s = _da_deflate(s, inflation)
    if frequency == "day":
        keep = np.concatenate([[True], ~s["filled"][1:]])
        d = s["date"][keep]
        v = s["value"][keep]
    else:
        e = _kal_period_last(s["date"], frequency) - 1                # seit 1.7.0 im Kern
        d = s["date"][e]
        v = s["value"][e]
    r_m1 = np.empty(int(max(len(v) - 1, 0)))
    _cext.ueb_ratio_m1(np.ascontiguousarray(np.asarray(v, dtype=np.float64).ravel()), r_m1)   # ueb_ratio_m1
    return {"r": r_m1, "date": _dates(d[1:]), "lvl": v, "ldate": _dates(d)}


def _bench_ok(b) -> bool:
    """benchmark: Zahl, Zahlenvektor oder ein einzelner Name (R: numerisch oder Text der Länge 1, kein Faktor)."""
    if isinstance(b, str):
        return True
    if isinstance(b, pd.Series):
        if isinstance(b.dtype, pd.CategoricalDtype):
            return False
        b = b.to_numpy()
    if isinstance(b, np.ndarray):
        if b.ndim > 1 or b.size == 0:
            return False
        if b.dtype.kind in "iuf":
            return True
        b = list(b.ravel())
    if isinstance(b, (list, tuple)):
        if len(b) == 1 and isinstance(b[0], str):
            return True
        return len(b) > 0 and all(isinstance(e, (int, float, np.integer, np.floating)) and not isinstance(e, (bool, np.bool_))
                                  for e in b)
    return isinstance(b, (int, float, np.integer, np.floating)) and not isinstance(b, (bool, np.bool_))


def _main_stream(seed, fn):
    """Hauptstrom (``fn`` für die Meldung eines ungültigen ``seed``)."""
    from ._gzu_lib import main_stream
    return main_stream(seed, fn)


def _ppy_default(frequency):
    return {"day": 252.0, "week": 52.0, "month": 12.0}[frequency]


def sharpe_test(x, y, *, frequency=("week", "day", "month"), method=("hac", "bootstrap"), B=2000, block=None,
                ppy=None, seed=None, studentize=True, kernel=None, prewhiten=None):
    """Test auf gleiche Sharpe Ratios (Ledoit & Wolf 2008).

    Prüft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, mit Standardfehlern für autokorrelierte,
    heteroskedastische und schwer verteilte Renditen (Ledoit & Wolf 2008; bei Volatilitätsclustern zusammen mit
    höherer Sharpe Ratio nicht verlässlich, siehe Wahl des Verfahrens): mit der Delta-Methode und Newey-West-Kovarianz
    (``"hac"``) oder einem Block-Bootstrap der Renditepaare (``"bootstrap"``, seit 1.6.5 studentisiert und zirkulär).
    Der klassische Jobson-Korkie-Test unterstellt Normalverteilung und unabhängige Renditen und ist für Finanzdaten zu
    optimistisch.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als
        ohne Schwankung; die Sharpe Ratio ist dann nicht definiert (Abbruch; bis 1.6.6 nur bei Varianz genau 0).

    Wahl des Verfahrens und entartete Fälle (seit 1.7.0, Zahlen seit 1.7.1):
        Gemessen in einer Studie mit simulierten Renditen (echte Märkte nicht geprüft; 120 bis 1250 Perioden, Sharpe
        Ratio 0,1 je Periode, je Zelle 10 000 Läufe, nominal 5 Prozent): Der Standard ``method = "hac"``
        (Delta-Methode mit Newey-West) lehnte die Nullhypothese gleicher Sharpe Ratios bei unabhängigen Renditen
        (normal, t-verteilt, schief) in 5,0 bis 7,3 Prozent der Läufe ab (bei 120 Perioden 6,0 bis 7,3, ab 250
        Perioden höchstens 5,9 Prozent), bei Autokorrelation (AR(1) 0,2) und Volatilitätsclustern (GARCH) in 5,8 bis
        8,1 Prozent (GARCH mit t-Schocks 7,3 bis 7,5 Prozent bei jeder Länge). Nicht verlässlich ist er bei
        Volatilitätsclustern zusammen mit höherer Sharpe Ratio: mit GARCH-Renditen (alpha + beta = 0,975) und einer
        Sharpe Ratio ab etwa 0,2 je Periode (bei Wochenrenditen etwa 1,4 p. a., bei Tagesrenditen etwa 3,2 p. a.)
        deckte das 95-Prozent-Intervall den wahren Unterschied nur in 80 bis 89 Prozent der Fälle; bei 0,3 je Periode
        lehnte er in 15 bis 17 Prozent der Läufe ab. Mehr Daten helfen dort nicht (1250 Perioden waren schlechter als
        250). Bei 0,1 je Periode und kleinem Unterschied lag die Überdeckung bei 91 bis 93 Prozent. Der studentisierte
        Bootstrap (``method = "bootstrap"``, Ledoit & Wolf 2008) lag bei GARCH mit t-Schocks bei 4,3 bis 6,2 Prozent
        (0,1 je Periode) bzw. 10 bis 14 Prozent (0,3 je Periode); bei 120 Perioden lehnte er mit der
        Standard-Blocklänge eher zu selten ab (3,4 bis 4,3 Prozent). Er ist deutlich langsamer (mit B = 999 in der
        Studie 60- bis 140-mal) und nur mit ``seed`` wiederholbar; bei Volatilitätsclustern ist er dem Standard
        vorzuziehen. Die Delta-Methode mit ``kernel = "qs"`` und ``prewhiten = True`` lag bei 4,9 bis 6,2 (unabhängig)
        bzw. 5,0 bis 7,2 Prozent (abhängig). Der nicht studentisierte Bootstrap (``studentize = False``) deckte in
        keiner Zelle besser ab als der Standard (Überdeckung 90,3 bis 94,4 Prozent, Fehlalarm 5,2 bis 9,0 Prozent;
        gemessen bis 500 Perioden); von ihm wird abgeraten. Identische Reihen und proportionale Reihen (``y = c * x``
        mit ``c > 0``, bis auf die Rundung; relativ höchstens 1e-12 je Wert) haben dieselbe Sharpe Ratio; der Test ist
        dann entartet und liefert Differenz 0, ``se = 0``, ``z = 0`` und ``p_value = 1`` (proportionale Reihen mit
        Hinweis; bis 1.6.6 NaN, in Python ein Abbruch).

    Args:
        x, y: Zwei Renditequellen derselben Art (nicht mischen, sonst Fehler):

            - numerische Vektoren einfacher Periodenrenditen als Anteil (0.01 = 1 %), gleich lang und zeitgleich;
              Paare mit einem nicht endlichen Wert werden entfernt;
            - ``SimLevResult`` aus ``simulation()`` (verwendet wird der um Ein- und Auszahlungen bereinigte
              Wertindex aus ``result_index()``; bei ``"day"`` ohne aufgefüllte Tage) oder ``data.frame`` mit
              Spalte ``date`` und einer Wertspalte (``value``, sonst die erste numerische Spalte; Niveaus, keine
              Renditen). Daraus werden Renditen von Periodenende zu Periodenende der ``frequency`` gebildet und
              nur gemeinsame Perioden-Enddaten verwendet.
        frequency: Periodenlänge: ``"week"`` (Standard, ISO-Wochen), ``"day"`` oder ``"month"``. Bei
            Vektor-Eingabe bestimmt sie nur den Standardwert von ``ppy``.
        method: "hac" (Standard): Delta-Methode mit HAC-Kovarianz (Standard Newey-West, Bartlett-Kern, Lag ⌊4
            (T/100)^(2/9)⌋; siehe kernel, prewhiten); "bootstrap": seit 1.6.5 studentisierter zirkulärer
            Block-Bootstrap der Renditepaare nach Ledoit & Wolf (2008, Abschnitt 3.2.2, siehe studentize und Details);
            mit studentize = ``False`` stationärer Block-Bootstrap wie bis 1.6.4 (Standardfehler = Standardabweichung
            der Bootstrap-Differenzen, p-Wert = Anteil der Wiederholungen mit |d^* - d| ≥ |d|, Intervall = 2.5- und
            97.5-%-Quantil der Bootstrap-Differenzen).
        B: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 2000); nur bei ``method = "bootstrap"``.
            Seit 1.6.4 höchstens 10^8.
        block: Blocklänge in Perioden: mit studentize = ``True`` die feste Länge b der Blöcke des zirkulären
            Block-Bootstraps (ganze Zahl), sonst die mittlere Blocklänge des stationären Bootstraps (geometrisch
            verteilte Blocklängen, Blöcke laufen zyklisch über das Ende); ``None`` (Standard) = max(2, round(T^(1/3)))
            mit T = Anzahl Renditepaare. Nur bei method = "bootstrap".
            Seit 1.6.4 eine Zahl ≥ 1. Mit studentize = ``True`` seit 1.6.5 höchstens T/4: die Block-Kovarianz Ψ*
            braucht mindestens 4 Blöcke (l = floor(T/b) ≥ 4, sonst Fehler; bei weniger Blöcken ist sie singulär und
            p-Wert und Intervall sind unbrauchbar). Die Güte des Tests sinkt schon vorher mit wachsender Blocklänge;
            T/4 ist nur die Mindestbedingung.
        ppy: Perioden je Jahr für die Annualisierung. ``None`` (Standard) = bei Vektoren 252 (``"day"``), 52
            (``"week"``) bzw. 12 (``"month"``); bei Ergebnissen und DataFrames aus den gemeinsamen Daten
            geschätzt: (Anzahl Perioden - 1) / (Zeitspanne in Tagen / 365.25).
            Seit 1.6.4 eine Zahl > 0.
        seed: Startwert für den Bootstrap (Standard ``None``). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
            Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau
            einmal ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte
            Aufrufe liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.
        studentize: Logisch (seit 1.6.5, Standard ``True``): bei method = "bootstrap" der studentisierte zirkuläre
            Block-Bootstrap nach Ledoit & Wolf (2008); ``False`` = der nicht studentisierte stationäre Block-Bootstrap
            bis 1.6.4 (bitgleich). Von ``studentize = False`` wird abgeraten (siehe Wahl des Verfahrens).
        kernel: Kern der HAC-Kovarianz (seit 1.6.5): "bartlett" (Lag ⌊4 (T/100)^(2/9)⌋) oder "qs" (Quadratic Spectral
            mit automatischer Bandbreite S_T = 1.3221 (α(2) T)^(1/5) nach Andrews 1991 aus AR(1)-Näherungen je
            Moment). ``None`` (Standard) = "bartlett" bei method = "hac" (bitgleich zu 1.6.4 außer 142), "qs" beim
            studentisierten Bootstrap (Standardfehler der Ausgangsstichprobe wie bei Ledoit & Wolf 2008). Die
            automatische Bandbreite hängt seit 1.7.1 nicht von der Maßeinheit der Renditen ab: jede Momentreihe geht
            mit dem Gewicht 1/s_a^4 ein (s_a^2 Innovationsvarianz ihrer AR(1)-Näherung), also α(2) = Σ_a 4 ρ_a^2/(1 -
            ρ_a)^8 / Σ_a (1 - ρ_a)^-4. Bis 1.7.0 und im R-Paket PeerPerformance (``sharpeTesting``) ist das Gewicht 1;
            dort hängt das Ergebnis leicht von der Einheit ab (Anteil oder Prozent; z um bis etwa 0,07).
        prewhiten: Logisch (seit 1.6.5): Prewhitening mit einem VAR(1) nach Andrews & Monahan (1992). ``None``
            (Standard) = ``False`` bei method = "hac", ``True`` beim studentisierten Bootstrap. Außer bei Bartlett
            ohne Prewhitening (Newey-West wie bisher) rechnet SimLev den Schätzer von Ledoit & Wolf (2008, Abschnitt
            3.1) mit dem Faktor T/(T - 4). Seit 1.7.1 schätzt SimLev das VAR(1) auf je Moment normierten Momenten und
            prüft die Singularität dort, also unabhängig von der Maßeinheit (bis 1.7.0 brach es schon bei Streuungen
            je Periode um 1e-6 ab).

    Returns:
        Benannter numerischer Vektor: ``sharpe_x``, ``sharpe_y`` (Sharpe Ratios p. a.), ``difference`` (``sharpe_x
        - sharpe_y``, p. a.), ``se`` (Standardfehler der Differenz, p. a.), ``z`` (``difference / se``),
        ``p_value`` (zweiseitig, Anteil), ``ci_low``, ``ci_high`` (95-%-Intervall der Differenz, p. a.) und ``n``
        (Anzahl verwendeter Renditepaare).

    Details:
        Fertige Simulationen lassen sich direkt vergleichen: ``x`` und ``y`` dürfen Ergebnisse von
        ``simulation()`` sein. Die Sharpe Ratio ist hier Mittelwert / Standardabweichung der Periodenrenditen,
        ohne Abzug eines risikolosen Zinses, annualisiert mit √(ppy).

        Mindestens 10 gemeinsame Renditepaare sind nötig, und keine der beiden Reihen darf die Varianz 0 haben
        (sonst Fehler). Identische Reihen ergeben ``difference = 0``, ``se = 0``, ``z = 0`` und ``p_value = 1``.

        Studentisierter Bootstrap (Standard bei method = "bootstrap" seit 1.6.5, Ledoit & Wolf 2008, Abschnitt 3.2.2
        und Bemerkung 3.2): Δ = μ_x/σ_x - μ_y/σ_y; Standardfehler s(Δ) = √(∇f' Ψ ∇f / T) (Gl. 5) mit der HAC-Kovarianz
        der Momente (r_x, r_y, r_x^2, r_y^2); Teststatistik d = |Δ| / s(Δ). Je Wiederholung m werden Blöcke der festen
        Länge b mit gleichverteiltem Start zyklisch gezogen; der Standardfehler der Stichprobe ist s(Δ^*_m) aus Ψ^* =
        l^-1 Σ_j ζ_j ζ_j', ζ_j = b^(-1/2) Σ_{t=1..b} y^*_{(j-1)b+t}, l = ⌊T/b⌋ (Gl. 8), d^*_m = |Δ^*_m - Δ| /
        s(Δ^*_m). p-Wert (#{d^*_m ≥ d} + 1)/(B + 1) (Gl. 9), Intervall Δ ± z^*_0.95 s(Δ) mit dem 95-%-Quantil der
        d^*_m (Gl. 7); se ist s(Δ), z = difference / se. Die Blocklänge wählt SimLev nicht datenabhängig (die
        Kalibrierung von Ledoit & Wolf, Algorithmus 3.1, ist nicht umgesetzt).

    Literatur:
        Ledoit, O. & Wolf, M. (2008), Robust performance hypothesis testing with the Sharpe ratio, Journal of
        Empirical Finance 15(5), 850-859.
        Andrews, D. W. K. (1991), Heteroskedasticity and autocorrelation consistent covariance matrix estimation,
        Econometrica 59(3), 817-858. Andrews, D. W. K. & Monahan, J. C. (1992), An improved heteroskedasticity and
        autocorrelation consistent covariance matrix estimator, Econometrica 60(4), 953-966.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["a"] = 100 * np.cumprod(1 + rng.normal(4e-4, 0.01, n))
        d["b"] = 100 * np.cumprod(1 + rng.normal(2e-4, 0.01, n))
        print(simlev.sharpe_test(d[["date", "a"]], d[["date", "b"]]))
    """
    _e5_choice(frequency, ("week", "day", "month"), "sharpe_test", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    _e5_choice(method, ("hac", "bootstrap"), "sharpe_test", "method")
    frequency = _match_arg(frequency, ("week", "day", "month"))
    method = _match_arg(method, ("hac", "bootstrap"))
    # seit 1.6.4: B, block, ppy und seed vor der Rechnung
    B = chk_int1(B, "sharpe_test", "B")
    chk_max(B, SL_MAX_N, "sharpe_test", "B")   # seit 1.6.4 (wie n)
    block = chk_num1(block, "sharpe_test", "block", lo=1, null_ok=True)
    ppy = chk_num1(ppy, "sharpe_test", "ppy", lo=0, lo_open=True, null_ok=True)
    seed = chk_scalar(seed)
    if seed is not None:
        _gzu_lib.check_seed(seed, "sharpe_test")
    # seit 1.6.5: studentisierter zirkulärer Block-Bootstrap (Standard), Kern und Prewhitening
    from ._ipr_pruefen import chk_bool1
    studentize = chk_bool1(studentize, "sharpe_test", "studentize")
    kernel = chk_scalar(kernel)
    if kernel is not None:
        _e5_choice(kernel, ("bartlett", "qs"), "sharpe_test", "kernel")
    prewhiten = chk_scalar(prewhiten)
    if prewhiten is not None:
        prewhiten = chk_bool1(prewhiten, "sharpe_test", "prewhiten")
    stud = method == "bootstrap" and studentize
    kernel = kernel if kernel is not None else ("qs" if stud else "bartlett")
    prewhiten = prewhiten if prewhiten is not None else stud
    if stud and block is not None and block != math.trunc(block):
        chk_stop("b2b.st_block_ganz", "sharpe_test")
    a = _ret_from(x, frequency)
    b = _ret_from(y, frequency)
    if (a["date"] is None) != (b["date"] is None):
        chk_stop("b2b.m_sharpe_test")
    if a["date"] is not None:
        # seit 1.6.5: erst die gemeinsamen Perioden-Enddaten, dann die Renditen zwischen ihnen
        la, lb = _days(a["ldate"]).tolist(), _days(b["ldate"]).tolist()
        sb = set(lb)
        cl = list(dict.fromkeys([v for v in la if v in sb]))
        sc = set(cl)
        nskip = len(set(la) - sc) + len(set(lb) - sc)
        if nskip > 0:
            _message(chk_msg("b2.st_luecke", "sharpe_test", nskip))
        pa = {}
        for i, v in enumerate(la):
            pa.setdefault(v, i)
        pb = {}
        for i, v in enumerate(lb):
            pb.setdefault(v, i)
        va = np.asarray(a["lvl"], dtype=np.float64)[[pa[c] for c in cl]]
        vb = np.asarray(b["lvl"], dtype=np.float64)[[pb[c] for c in cl]]
        ra = np.empty(int(max(len(cl) - 1, 0)))
        _cext.ueb_ratio_m1(np.ascontiguousarray(va.ravel()), ra)   # seit 1.7.0 im Kern (ueb_ratio_m1)
        rb = np.empty(int(max(len(cl) - 1, 0)))
        _cext.ueb_ratio_m1(np.ascontiguousarray(vb.ravel()), rb)
        common = cl[1:]
        # seit 1.7.0: ppy aus den gemeinsamen Enddaten im Kern (sl_kal_ppy, Regel 0); ohne gemeinsame Enddaten die
        # Rohwarnungen von R's range() (bis 1.6.6 hier Abbruch „max() iterable argument is empty“)
        if ppy is None and not common:
            _sw.warn("no non-missing arguments to min; returning Inf")
            _sw.warn("no non-missing arguments to max; returning -Inf")
        day = np.asarray(common, dtype=np.float64)
    else:
        if len(a["r"]) != len(b["r"]):
            raise ValueError(chk_msg("m.sharpe_test", len(a["r"]), len(b["r"])))
        ra, rb = a["r"], b["r"]
        if ppy is None:
            ppy = _ppy_default(frequency)
        day = np.zeros(0)
    ok = np.isfinite(ra) & np.isfinite(rb)
    ra = np.ascontiguousarray(ra[ok], dtype=np.float64)
    rb = np.ascontiguousarray(rb[ok], dtype=np.float64)
    Tn = len(ra)
    if Tn < 10:
        raise ValueError(chk_msg("m.sharpe_test_2", Tn))
    # seit 1.7.0 im Kern (sharpe_delta, sharpe_boot in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R: Schwankung, Sharpe Ratios, identische Reihen, Delta-Methode mit HAC-Kovarianz, Standard-block,
    # Bootstrap (studentisiert nach Ledoit & Wolf 2008, Abschnitt 3.2.2; sonst stationär), Skalierung mit sqrt(ppy)
    from ._ueb_dependence_core import sharpe_boot, sharpe_delta
    par = [_NAN if ppy is None else float(ppy), 1.0 if method == "bootstrap" else 0.0, 1.0 if stud else 0.0,
           2.0 if kernel == "qs" else 1.0, 1.0 if prewhiten else 0.0, _NAN if block is None else float(block), 1.0, 1.0]
    out, aux, info = sharpe_delta(ra, rb, day, par)
    code, flags = int(info[2]), int(info[3])
    if code in (1, 2):
        chk_stop("b2b.m_sharpe_test_2", "x" if code == 1 else "y")
    if code == 3:
        chk_stop("b2b.st_prewhiten", "sharpe_test")
    if code == 4:
        chk_stop("b2b.st_bandbreite", "sharpe_test")
    if flags & 2:
        _sw.warn("NaNs produced")
    if code == 5:
        chk_stop("b2.st_block", "sharpe_test", Tn)
    if code == 6:
        chk_stop("pf2.st_bloecke", "sharpe_test", Tn // 4, Tn)
    names = ["sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high", "n"]
    if flags & 4:   # seit 1.7.0: proportionale Reihen wie identische (p = 1)
        _message(chk_msg("k.sharpe_prop"))
    if info[1]:
        return pd.Series(out, index=names, dtype=np.float64)
    S = _main_stream(seed, "sharpe_test")
    bo = sharpe_boot(ra, rb, [1.0 if stud else 0.0, float(info[0]), float(B), 1.0] + [float(v) for v in aux], S)
    if bo[9] > 0:
        chk_stop("b2.st_var0", "sharpe_test", int(bo[9]), int(B))
    return pd.Series(bo[:9], index=names, dtype=np.float64)


# ═══════════════════════════════════════════════════════════════════════════
# overfit_reality_check
# ═══════════════════════════════════════════════════════════════════════════

def overfit_reality_check(x, *, benchmark=None, B=999, block=None, frequency=("week", "day", "month"), dates=None, seed=None):
    """White Reality Check und Hansen-SPA-Test.

    Prüft, ob die beste von K Strategien (z. B. alle Punkte einer Parametersuche) eine Benchmark mehr als zufällig
    schlägt, unter Berücksichtigung, dass die beste aus vielen gewählt wurde. Der SPA-Test (Hansen 2005) ist
    weniger empfindlich gegen schlechte, irrelevante Strategien als der Reality Check (White 2000). Beide mit
    stationärem Block-Bootstrap der Ueberrenditen d_t,k = r_t,k - b_t.

    Die SPA-Statistik der Daten ist mit ω_k studentisiert, der Streuung von √T d̄_k, geschätzt mit dem Kernschätzer,
    der zum stationären Bootstrap passt (seit 1.6.6; Autokovarianz zum Lag i mit Gewicht (1 - i/T) ρ^i + (i/T)
    ρ^(T-i), ρ = 1 - 1/block; Politis & Romano 1994; Kernschätzer wie in Python arch). Seit 1.7.1 ist auch jede
    Bootstrap-Wiederholung mit ihrer eigenen Streuung ω*_k studentisiert (derselbe Kernschätzer auf der gezogenen
    Reihe; ein Kandidat ohne Schwankung in der gezogenen Reihe zählt in dieser Wiederholung nicht). Das weicht bewusst
    von Hansen (2005) ab, der ω_k der Daten für alle Wiederholungen nimmt: Mit Blöcken länger als eine Periode ist ω_k
    verrauscht und im Mittel zu klein, und die SPA lehnte ohne echten Vorteil zu oft ab (die Simulation der Quelle
    nutzt Blocklänge 1). Gemessen nur mit simulierten Daten (echte Märkte sind nicht geprüft; Renditen ohne Vorteil,
    ``B = 499``, Standardblock, Anteil ``p_spa < 0.05``, dieselben Datensätze vor und nach 1.7.1): normalverteilt mit
    50 Strategien und 250 Perioden 5,2 % (bis 1.7.0 10,5 %), mit 120 Perioden 5,8 % (14,7 %), mit 10 Strategien und
    250 Perioden 5,8 % (7,9 %; je 4000 Datensätze), mit 25 zusätzlichen deutlich schlechteren Strategien 4,3 % (8,6
    %), GARCH(1,1) mit t-Schocks 4,8 % (8,9 %; je 2000), 200 Strategien 6,5 % (600 Datensätze). Preis: etwas weniger
    Trennschärfe – einen Vorteil, den ein Test mit bekannter Verteilung ohne Vorteil in 80 % der Fälle findet, fand
    die SPA in 74,6 % statt 81,2 % (normal) bzw. 76,4 % statt 82,2 % (GARCH-t) der Datensätze (50 Strategien, 250
    Perioden, je 500) – und gut die doppelte Rechenzeit (50 Strategien, 250 Perioden, ``B = 499``: 0,07 statt 0,03 s).
    Der Reality Check (``p_rc``) ist unverändert. Bis 1.6.5 kam ω_k aus der Standardabweichung derselben B
    Bootstrap-Mittel, aus denen auch der p-Wert gezählt wird; die SPA-p-Werte schwankten dadurch mit ``seed`` etwa
    doppelt so stark wie bei arch und änderten sich mit 1.6.6 (der Reality Check nicht).

    Trennschärfe des Reality Checks bei unruhigen Daten: Er ist nicht studentisiert, Strategien mit zufällig großer
    Schwankung bestimmen sein Maximum. Unter GARCH(1,1) mit t-Schocks (50 Strategien, nur simulierte Daten) fand er
    einen Vorteil, den ein Test mit bekannter Verteilung ohne Vorteil in rund 80 % der Fälle findet, nur in 53, 58
    bzw. 63 % der Datensätze (120, 250, 500 Perioden; die SPA seit 1.7.1 in 76 % bei 250 Perioden). Bei unruhigen
    Daten ist ``p_spa`` vorzuziehen.

    Args:
        x: Renditequelle:

            - ``SimLevParamSearch`` aus ``param_search()`` mit gespeicherten Renditen (``keep_returns = "day"``);
              verwendet werden ``x["returns"]`` (tägliche Renditen je Punkt, Spalten ``p<id>``) und
              ``x["dates"]``;
            - numerische Matrix oder DataFrame nur aus numerischen Spalten (ohne Datumsspalte): Zeilen = Perioden,
              Spalten = Strategien, einfache Renditen als Anteil (0.01 = 1 %); ohne Spaltennamen heißen die
              Spalten ``p1``, ``p2``, ...

            Spalten ohne endlichen Wert werden verworfen, danach alle Zeilen mit einem fehlenden Wert. Bei
            ``print()``: Objekt der Klasse ``SimLevRealityCheck``.
        benchmark: Vergleich: ``None`` (Standard) = Rendite 0; eine einzelne Zahl oder Zeichenkette =
            Spaltennummer bzw. -name in ``x`` (nach dem Verwerfen leerer Spalten), diese Spalte wird aus den
            Kandidaten entfernt; ein numerischer Vektor (Länge > 1) = Benchmark-Renditen als Anteil mit genau
            einem Wert je Periode nach Aggregation und Entfernen unvollständiger Zeilen.
            Seit 1.6.4 eine Spaltennummer als ganze Zahl, kein Faktor.
        B: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 999).
            Seit 1.6.4 höchstens 10^8.
        block: Mittlere Blocklänge des stationären Bootstraps in Perioden (geometrisch verteilte Blocklängen,
            zyklisch); ``None`` (Standard) = ``max(2, round(T^(1/3)))`` mit T = Anzahl Perioden.
            Seit 1.6.4 eine Zahl ≥ 1.
        frequency: Periodenlänge: ``"week"`` (Standard), ``"day"`` oder ``"month"``. Mit Datum (bei
            ``SimLevParamSearch`` immer, bei Matrizen über ``dates``) werden die Renditen geometrisch zu
            ISO-Wochen bzw. Kalendermonaten verkettet; ohne Datum wird nicht aggregiert, die Zeilen gelten dann
            als Perioden.
        dates: Datum je Zeile von ``x`` (Date oder umwandelbar), nur bei Matrix-Eingabe für die Aggregation;
            ``None`` (Standard) = keine Aggregation. Bei ``SimLevParamSearch`` wird ``x["dates"]`` verwendet.
        seed: Startwert (Standard ``None``). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
            reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit ``None`` wird genau einmal
            ein Startwert aus dem Zufallszustand von SimLev gezogen (siehe ``simlev_seed()``), wiederholte Aufrufe
            liefern dann verschiedene Ergebnisse. ``numpy.random.seed()`` wirkt nicht.

    Returns:
        Objekt der Klasse ``SimLevRealityCheck``, eine Liste mit ``p_rc`` (p-Wert Reality Check), ``p_spa``
        (p-Wert SPA, konsistente Variante), ``p_spa_lower``, ``p_spa_upper`` (untere und obere SPA-Variante),
        ``best`` (Name der Spalte mit der höchsten mittleren Überrendite), ``mean_excess`` (benannter Vektor:
        mittlere Überrendite je Periode gegenüber ``benchmark``, Anteil, nicht annualisiert), ``n`` (Anzahl
        Perioden), ``k`` (Anzahl Kandidaten) und ``B``. Kleiner p-Wert = die beste Strategie schlägt die Benchmark
        auch nach Berücksichtigung der Auswahl.

    Details:
        Eingabe ist eine Parametersuche oder eine Renditematrix mit einer Spalte je Strategie. Mehrere fertige
        Simulationen (Liste von ``SimLevResult``) werden vorher zu einer Matrix zusammengefasst, z. B. mit
        ``sapply(liste, function(r) { v <- result_index(r)$value; v[-1] / v[-length(v)] - 1 })`` (gleicher
        Kalender aller Läufe vorausgesetzt; Datum dazu ``result_index(liste[[1]])$date[-1]``), siehe Beispiel.

    Literatur:
        White, H. (2000), A reality check for data snooping, Econometrica 68(5); Hansen, P. R. (2005), A test for
        superior predictive ability, Journal of Business & Economic Statistics 23(4).

    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(4)
        R = rng.normal(0, 0.01, (800, 10)); R[:, 1] += 0.003   # eine Strategie mit echter Überrendite
        print(simlev.overfit_reality_check(R, B=200, frequency="day", seed=1))
    """
    _e5_choice(frequency, ("week", "day", "month"), "overfit_reality_check", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = _match_arg(frequency, ("week", "day", "month"))
    # seit 1.6.4: benchmark nur Zahl(en) oder ein Name (vorher Kategorie als Codes), Spaltennummer ganz; B, block,
    # seed vorab
    if (isinstance(benchmark, pd.Categorical) or (isinstance(benchmark, pd.Series) and isinstance(benchmark.dtype, pd.CategoricalDtype))):
        chk_stop("faktor", "overfit_reality_check", "benchmark")
    if benchmark is not None and not _bench_ok(benchmark):
        chk_stop("e2.benchmark", "overfit_reality_check")
    B = chk_int1(B, "overfit_reality_check", "B")
    chk_max(B, SL_MAX_N, "overfit_reality_check", "B")   # seit 1.6.4 (wie n)
    block = chk_num1(block, "overfit_reality_check", "block", lo=1, null_ok=True)
    seed = chk_scalar(seed)
    if seed is not None:
        _gzu_lib.check_seed(seed, "overfit_reality_check")
    rr = _ext("_ueb_overfitting", "_of_returns")(x, frequency, dates)
    Rf = rr["R"]
    if isinstance(Rf, pd.DataFrame):
        R = Rf.to_numpy(dtype=np.float64)
        cn = [str(c) for c in Rf.columns]
    else:
        R = np.asarray(Rf, dtype=np.float64)
        cn = ["p%d" % (j + 1) for j in range(R.shape[1])]
    if benchmark is None:
        b = np.zeros(R.shape[0])
    else:
        bl = benchmark.to_numpy() if isinstance(benchmark, pd.Series) else benchmark
        barr = np.atleast_1d(np.asarray(bl, dtype=object)).ravel()
        if barr.size == 1:
            e = barr[0]
            # seit 1.6.5: Nummer = Spalte der Eingabe (bei einer Suche die id); leere Spalte: Fehler
            if isinstance(e, str):
                j = cn.index(e) + 1 if e in cn else None
            else:
                try:
                    f = float(e)
                    j0 = int(f) if math.isfinite(f) and f == math.trunc(f) else None
                except (TypeError, ValueError):
                    j0 = None
                cols = [int(c) for c in np.asarray(rr["cols"]).ravel()]
                j = cols.index(j0) + 1 if j0 in cols else None
                if j is None and j0 is not None and 1 <= j0 <= max(cols):
                    chk_stop("b2.bench_leer", "overfit_reality_check")
            if j is None:
                chk_stop("b2.bench_spalte", "overfit_reality_check")
            b = R[:, j - 1].copy()
            R = np.delete(R, j - 1, axis=1)
            cn = cn[:j - 1] + cn[j:]
        else:
            b = barr.astype(np.float64)
    if len(b) != R.shape[0]:
        chk_stop("rs.benchmark_laenge", "overfit_reality_check")
    # seit 1.6.5: Inf in der Vergleichsreihe Fehler, Perioden mit NA/NaN entfallen für alle
    if np.isinf(b).any():
        chk_stop("b2.bench_inf", "overfit_reality_check")
    if np.isnan(b).any():
        ok = ~np.isnan(b)
        R = R[ok]
        b = b[ok]
    if R.shape[0] < 3:                     # seit 1.6.5
        chk_stop("b2.rc_perioden", "overfit_reality_check")
    Tn, K = R.shape
    S = _main_stream(seed, "overfit_reality_check")
    if K == 0:              # kein Kandidat: wie R (Rohwarnung von max, Rohfehler von pmax; bis 1.6.6 numpy-Fehler)
        _sw.warn("no non-missing arguments to max; returning -Inf")
        raise ValueError("no arguments")
    # seit 1.7.0 im Kern (reality_check in core/slk_por_research.h; bis 1.6.6 hier mit einem Kernaufruf je Wiederholung),
    # wie R: D = R - b, colMeans, Standard-block, stationärer Bootstrap, Streuung fest aus den Daten, RC und SPA
    from ._ueb_dependence_core import reality_check
    fbar, out = reality_check(R, b, _NAN if block is None else float(block), int(B), S)
    jbest = int(out[4]) - 1
    return SimLevRealityCheck([
        ("p_rc", float(out[0])), ("p_spa", float(out[1])), ("p_spa_lower", float(out[2])), ("p_spa_upper", float(out[3])),
        ("best", cn[jbest]), ("mean_excess", pd.Series(fbar, index=cn)), ("n", Tn), ("k", K), ("B", int(B))])


class SimLevRealityCheck(RList):
    """Ergebnis von :func:`overfit_reality_check` (R-Klasse ``SimLevRealityCheck``)."""

    r_class = ("SimLevRealityCheck",)

    def format(self):
        out = [_sp("Reality Check und SPA: %d %s, %d Perioden, B = %d\n", int(self["k"]),
                   "Strategie" if int(self["k"]) == 1 else "Strategien", int(self["n"]), int(self["B"])),
               _sp("  Beste Strategie: %s (mittlere Überrendite %.4f je Periode)\n", str(self["best"]),
                   float(np.max(np.asarray(self["mean_excess"], dtype=np.float64)))),
               _sp("  p-Wert Reality Check (White):   %.3f\n  p-Wert SPA (Hansen, konsistent): %.3f  [untere %.3f, obere %.3f]\n",
                   self["p_rc"], self["p_spa"], self["p_spa_lower"], self["p_spa_upper"]),
               "  Lesart: kleiner p-Wert = die beste Strategie schlägt die Benchmark auch nach Berücksichtigung der Auswahl."]
        return "".join(out)


# ═══════════════════════════════════════════════════════════════════════════
# sharpe_min_track_record
# ═══════════════════════════════════════════════════════════════════════════

def sharpe_min_track_record(x, *, target=0, prob=0.95, frequency=("week", "day", "month"), ppy=None):
    """Mindestlänge einer Historie (Minimum Track Record Length, Bailey & López de Prado 2012).

    Wie viele Perioden braucht es, um mit Wahrscheinlichkeit ``prob`` sagen zu können, dass die wahre Sharpe Ratio
    über ``target`` liegt? MinTRL = 1 + (1 - γ_3 SR + (γ_4 - 1)/(4)SR^2) ((z_prob)/(SR - SR^*))^2 Dabei sind SR und
    SR^* Sharpe Ratios je Periode (Mittelwert / Standardabweichung, ohne Abzug eines risikolosen Zinses), γ_3 die
    Schiefe und γ_4 die Wölbung (nicht Exzess) der Renditen, geschätzt als Mittel von z^3 bzw. z^4 mit
    z = (r - Mittelwert)/s und der Standardabweichung s mit Teiler T - 1 (weder Populations- noch bereinigte
    Momente; der Unterschied zu den Populationsmomenten ist gering). Eingabe ist ein Renditevektor oder eine
    fertige Simulation bzw. Kursreihe.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als
        ohne Schwankung (Abbruch; bis 1.6.6 nur bei lauter gleichen Werten).

    Args:
        x: Renditequelle: numerischer Vektor einfacher Periodenrenditen als Anteil (0.01 = 1 %; nicht endliche
            Werte werden entfernt), ``SimLevResult`` aus ``simulation()`` (bereinigter Wertindex aus
            ``result_index()``) oder ``data.frame`` mit ``date`` und einer Wertspalte (``value``, sonst erste
            numerische Spalte; Niveaus). Die beiden letzten werden in Renditen der ``frequency`` umgerechnet.
            Seit 1.6.4 mindestens zwei endliche Renditen, die nicht alle gleich sind (sonst Fehler, in allen Sprachen
            wie bisher in R).
        target: Vergleichs-Sharpe-Ratio SR^* p. a. (Standard 0); intern durch √(ppy) geteilt.
        prob: Geforderte Sicherheit als Anteil (Standard 0.95 = 95 %).
            Seit 1.6.4 eine Zahl > 0 und < 1.
        frequency: Periodenlänge ``"week"`` (Standard, ISO-Wochen), ``"day"`` oder ``"month"``: bei
            ``SimLevResult`` und DataFrame die Aggregation (Wert am Periodenende); bei Vektoren nur für den
            Standardwert von ``ppy``.
        ppy: Perioden je Jahr. ``None`` (Standard) = bei Vektoren 252 (``"day"``), 52 (``"week"``) bzw. 12
            (``"month"``); sonst geschätzt als (Anzahl Renditen - 1) / (Zeitspanne in Tagen / 365.25).
            Seit 1.6.4 eine Zahl > 0.

    Returns:
        Benannter numerischer Vektor: ``sharpe`` (Sharpe Ratio p. a.), ``periods`` (vorhandene Perioden),
        ``needed_periods`` (MinTRL in Perioden; ``Inf``, wenn die Sharpe Ratio nicht über ``target`` liegt),
        ``needed_years`` (``needed_periods / ppy``), ``available_years`` (``periods / ppy``) und ``sufficient`` (1
        = ``periods >= needed_periods``, sonst 0).

    Literatur:
        Bailey, D. H. & Lopez de Prado, M. (2012), The Sharpe ratio efficient frontier, Journal of Risk 15(2).

    Beispiel::

        import numpy as np, simlev
        r = np.random.default_rng(1).normal(0.002, 0.02, 520)   # 10 Jahre Wochenrenditen
        print(simlev.sharpe_min_track_record(r, target=0, ppy=52))

    Bedeutung der Länge (seit 1.7.1):
        ``needed_periods`` ist die Länge, bei der die PSR zum Ziel ``target`` mit den eingesetzten Schätzwerten gerade ``prob``
        erreicht. Eine
        Historie dieser Länge reicht deshalb nur mit etwa 50 Prozent Chance: in einer Studie mit simulierten Renditen
        (echte Märkte nicht geprüft; Sharpe Ratio 0,06 bis 0,2 je Periode, ``target`` 0, ``prob`` 0,95) erreichte die
        Hälfte der Reihen ``sufficient`` bei 0,85 bis 1,03 dieser Länge (unabhängige Renditen), vier Fünftel erst beim
        1,9- bis 2,6-Fachen (bei Autokorrelation teils mehr). Bei GARCH-Renditen mit Sharpe Ratio 0,2 je Periode
        meldete die Funktion schon ab etwa 0,7 dieser Länge in der Hälfte der Fälle ``sufficient``, weil kurze Fenster
        die Sharpe Ratio überschätzen. Aus einer Stichprobe geschätzt schwankt die Länge stark (250 Perioden bei
        wahrer Länge 273: 5-Prozent-Punkt das 0,25-Fache, 95-Prozent-Punkt unendlich).
    """
    _e5_choice(frequency, ("week", "day", "month"), "sharpe_min_track_record", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = _match_arg(frequency, ("week", "day", "month"))
    # seit 1.6.4: target endlich, prob in (0, 1), ppy > 0
    target = chk_num1(target, "sharpe_min_track_record", "target")
    prob = chk_num1(prob, "sharpe_min_track_record", "prob", lo=0, hi=1, lo_open=True, hi_open=True)
    ppy = chk_num1(ppy, "sharpe_min_track_record", "ppy", lo=0, lo_open=True, null_ok=True)
    a = _ret_from(x, frequency)
    r = a["r"][np.isfinite(a["r"])]
    # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler wie in R (seit 1.7.0 prüft der Kern
    # die Schwankung)
    if len(r) < 2:
        chk_stop("renditen_entartet", "sharpe_min_track_record")
    if ppy is None:
        if a["date"] is not None:
            # (len(r) - 1) / Spanne der Daten in Jahren seit 1.7.0 im Kern (ueb_ppy_dates; Spanne 0 wie in
            # R: Inf, danach prüft der Kern)
            x_pd = np.asarray(_days(a["date"]), dtype=np.float64).ravel()
            o_pd = np.empty(1)
            _cext.ueb_ppy_dates(np.ascontiguousarray(np.asarray(x_pd, dtype=np.float64).ravel()), float(len(r)), o_pd)
            ppy = o_pd[0]
        else:
            ppy = _ppy_default(frequency)
    ppy = float(ppy)
    # seit 1.7.0 im Kern (ueb_sharpe_min_track): Momente, Mindestlänge 1 + (1 - g3 sr + (g4 - 1)/4 sr^2) (z / (sr - sr0))^2
    x_mt = np.ascontiguousarray(np.asarray(r, dtype=np.float64).ravel())
    o = np.empty(7)
    _cext.ueb_sharpe_min_track(x_mt, float(target), float(prob), ppy, 1.0, o)   # Schwelle 1e-10
    if o[0] == 1:
        chk_stop("renditen_entartet", "sharpe_min_track_record")
    return pd.Series(o[1:], index=["sharpe", "periods", "needed_periods", "needed_years", "available_years", "sufficient"],
                     dtype=np.float64)


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), [
    "sharpe_test", "overfit_reality_check", "sharpe_min_track_record", "SimLevRealityCheck", "_ret_from"
])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_analysis_tests import _NAN  # noqa: E402
from ._ind_analysis_tests import _num_vec  # noqa: E402

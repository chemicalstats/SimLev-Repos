"""Indikatorbibliothek (seit 1.6.6): adaptive Mittel, Ehlers-Filter, Hilbert-Trendmodus, Center of Gravity
(``indicator_adaptive_ma``, ``indicator_filter``, ``indicator_trend_mode``, ``indicator_cog``; Kern
``core/slk_ind_ehlers.h``; Gegenstück zu ``r/R/ind_indicators_ehlers.R``).

Wie :mod:`simlev._ind_indicators`: die Hüllen rechnen nichts; ``_ind_call`` prüft die Argumente gegen die Spezifikation
(erzeugt aus ``core/indikatoren.tsv``) und ruft den Kern. Hier stehen nur die Regeln zwischen Argumenten mit den
Meldungen ``i3b.*`` (``_regeln_i3b``, von ``_ind_call`` nach den Regeln von I2 gerufen) und die vier Funktionen.
"""
from __future__ import annotations

from ._ipr_pruefen import chk_stop
from ._ind_indicators import _ind_call, _wert

__all__ = ["indicator_adaptive_ma", "indicator_cog", "indicator_filter", "indicator_trend_mode"]


def _regeln_i3b(fn, sp, j, wahl, par):
    """Regeln zwischen Argumenten (Reihenfolge wie R ``.ind_regeln_i3b``)."""
    def w(a):
        return _wert(sp, par, a, j)
    if fn == "indicator_adaptive_ma":
        if wahl == "kama" and w("fast") > w("slow"):
            chk_stop("i3b.fast_slow", fn)
        if wahl == "frama" and w("n") % 2 != 0:
            chk_stop("i3b.frama_gerade", fn)
        if wahl == "mama" and w("slow_limit") > w("fast_limit"):
            chk_stop("i3b.limit", fn)
    if fn == "indicator_filter" and wahl == "bandpass" and not (8 * w("bandwidth") < w("period")):
        chk_stop("i3b.bandwidth", fn)


def indicator_adaptive_ma(x=None, *, n=None, method=("kama", "frama", "mama", "ehlers"), fast=None, slow=None,
                          fast_limit=None, slow_limit=None, trading=None, data=None, columns=None,
                          trading_days=("auto", "filled", "all")):
    """Adaptive gleitende Mittel: KAMA, FRAMA, MAMA, Instantaneous Trendline (Indikatorbibliothek; R
    ``indicator_adaptive_ma``).

    Gleitende Mittel, deren Tempo sich nach dem Kursverlauf richtet, auf Schlusskursen und Handelstagen. ``method``:

    - ``"kama"`` (Standard; Kaufman 1995): Effizienz ``ER = |C_t - C_{t-n}| / S`` mit ``S`` = Summe der ``n``
      Beträge der Änderungen (wie :func:`indicator_efficiency` mit ``type = "kaufman"``; flaches Fenster ``ER = 1``),
      ``SC = (ER (2 / (fast + 1) - 2 / (slow + 1)) + 2 / (slow + 1))^2``,
      ``KAMA_t = KAMA_{t-1} + SC (C_t - KAMA_{t-1})``. Start mit dem Kurs der Zeile ``n`` (Kaufman), NA vorn ``n``.
      Bedingung ``fast <= slow``.
    - ``"frama"`` (Ehlers 2005): ``n`` gerade; Spannen (größter minus kleinster Kurs) der letzten ``n / 2`` Kurse
      (``N1``), der ``n / 2`` Kurse davor (``N2``) und aller ``n`` Kurse (``N3``), je durch die Länge geteilt;
      Dimension ``D = log((N1 + N2) / N3) / log 2`` (ist eine Spanne 0, gilt der Vorwert, Start 0),
      ``alpha = exp(-4.6 (D - 1))`` auf ``[0.01, 1]``, ``FRAMA = alpha C + (1 - alpha) FRAMA_{t-1}``. Ehlers nimmt
      Hoch und Tief; hier Schlusskurse (dann kann ``D < 1`` sein, ``alpha`` wird auf 1 begrenzt). Start mit dem Kurs
      der Zeile ``n``, NA vorn ``n``.
    - ``"mama"`` (Ehlers 2001): MESA Adaptive Moving Average; Ergebnis mit ``mama`` und ``fama`` (Following Adaptive
      Moving Average). Der Hilbert-Kern misst Phase und Zykluslänge; ``alpha = fast_limit /
      dPhase`` (Phasenänderung in Grad, mindestens 1), mindestens ``slow_limit``; ``MAMA = alpha C + (1 - alpha)
      MAMA_{t-1}``, ``FAMA = 0.5 alpha MAMA + (1 - 0.5 alpha) FAMA_{t-1}``. Bedingung ``slow_limit <= fast_limit``.
    - ``"ehlers"`` (Instantaneous Trendline, Ehlers 2001; Fassung mit dem Hilbert-Zyklus nach):
      Mittel der Kurse über die gemessene Zykluslänge (``floor(SmoothPeriod + 0.5)`` Zeilen), mit den Gewichten
      4, 3, 2, 1 über die letzten vier Werte geglättet.

    Der Hilbert-Kern (``"mama"``, ``"ehlers"``, :func:`indicator_trend_mode`) rechnet wie Ehlers ab der sechsten Zeile
    eines Abschnitts mit Startwerten 0; MAMA und FAMA starten mit dem Kurs der fünften Zeile (eigene Festlegung wie
    bei KAMA; Ehlers startet mit 0). Ausgegeben wird erst nach dem Rückblick von TA-Lib: NA vorn 32 (``"mama"``) bzw.
    63 (``"ehlers"``). TA-Lib ``KAMA``, ``MAMA`` und ``HT_TRENDLINE`` rechnen mit ``fma`` und anderem Vorlauf; die Werte
    stimmen erst nach dem Abklingen überein. Eingabeform, Handelstage, fehlende Werte (jeder Abschnitt läuft neu an)
    und Hinweise wie bei :func:`indicator_ma`.

    .. indikatoren.tsv: Beginn Argumente indicator_adaptive_ma
    Args:
        x: Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie ``data``).
        n: Fenster in Handelstagen (``"kama"``: Änderungen der Effizienz, ``"frama"``: Kurse, gerade); nicht für
            ``"mama"`` und ``"ehlers"``. Standards in der Tabelle unten.
        method: ``"kama"`` (Standard), ``"frama"``, ``"mama"`` oder ``"ehlers"`` (Instantaneous Trendline).
        fast, slow: Nur ``"kama"``: Fenster der schnellsten und der langsamsten Glättung (EMA-Fenster, Gewicht 2 /
            (n + 1)); ``fast <= slow``.
        fast_limit, slow_limit: Nur ``"mama"``: größtes und kleinstes Gewicht, ``slow_limit <= fast_limit``.
        trading, data, columns, trading_days: Eingabeform und Handelstage wie bei ``indicator_ma``.
    .. indikatoren.tsv: Ende Argumente indicator_adaptive_ma

    Standards je Methode (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_adaptive_ma
    method    n              fast          slow           fast_limit      slow_limit       Quelle
    --------  -------------  ------------  -------------  --------------  ---------------  -------------------------------------
    "kama"    10 (Erfinder)  2 (Erfinder)  30 (Erfinder)  –               –                Kaufman 1995 (TT98)
    "frama"   16 (Erfinder)  –             –              –               –                Ehlers 2005
    "mama"    –              –             –              0.5 (Erfinder)  0.05 (Erfinder)  Ehlers 2001
    "ehlers"  –              –             –              –               –                Ehlers 2001 (Instantaneous Trendline)

    Bereiche: n: ganze Zahl ≥ 1 (kama); ganze Zahl ≥ 2 (frama); fast: ganze Zahl ≥ 1; slow: ganze Zahl ≥ 1; fast_limit: Zahl > 0 und ≤ 1; slow_limit: Zahl > 0 und ≤ 1.
    .. indikatoren.tsv: Ende indicator_adaptive_ma

    .. indikatoren.tsv: Beginn Beispiel indicator_adaptive_ma
    Beispiel::

        import numpy as np, pandas as pd, simlev
        x = 100 + np.cumsum(np.array([0, 0.4, -0.2, 0.7, 0.4, -0.2, 0.7, 0.2, -0.4, 0.8, 0.5, -0.4, 0.3, 0.6, -0.1, 0.2]))
        print(simlev.indicator_adaptive_ma(x, n=5))
        print(simlev.indicator_adaptive_ma(x, n=4, method="frama"))
        y = 100 + 5 * np.sin(np.arange(1, 121) / 4)
        print(simlev.indicator_adaptive_ma(y, method="mama"))
    .. indikatoren.tsv: Ende Beispiel indicator_adaptive_ma
    """
    return _ind_call("indicator_adaptive_ma", x, method,
                     {"n": n, "fast": fast, "slow": slow, "fast_limit": fast_limit, "slow_limit": slow_limit},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_filter(x=None, *, period=None, type=None, period2=None, poles=None, bandwidth=None, gamma=None, q=None,
                     trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Ehlers-Filter und Kalman-Filter (Indikatorbibliothek; R ``indicator_filter``).

    Rekursive Filter auf Schlusskursen und Handelstagen. ``type`` (Pflicht):

    - ``"supersmoother"`` (Ehlers 2013/2014): ``a = exp(-1.414 · 3.14159 / P)``, ``b = 2 a cos(1.414 · 180° / P)``,
      ``SS = (1 - b + a^2) (x + x_1) / 2 + b SS_1 - a^2 SS_2``.
    - ``"butterworth"`` (Ehlers, „Poles, Zeros, and Higher Order Filters“): ``poles`` 2 oder 3.
    - ``"gauss"`` (Ehlers, „Gaussian and Other Low Lag Filters“): ``poles`` 1 bis 4, ``beta = (1 - cos(2 pi / P)) /
      (2^(1/poles) - 1)``, ``alpha = -beta + sqrt(beta^2 + 2 beta)``.
    - ``"highpass"`` (Ehlers 2024): zweipoliger Hochpass mit den Koeffizienten des Super Smoothers.
    - ``"ultimate"`` (Ehlers 2024): Ultimate Smoother ``x - highpass``.
    - ``"bandpass"`` (Ehlers 2006, Swiss Army Knife): Mitte ``period``, Breite ``bandwidth`` (``delta``), Bedingung
      ``bandwidth < period / 8``.
    - ``"laguerre"`` (Ehlers 2004): vier Laguerre-Stufen mit Dämpfung ``gamma``,
      ``(L0 + 2 L1 + 2 L2 + L3) / 6``; Start im Gleichgewicht (alle Stufen = erster Kurs; Ehlers
      startet mit 0). Die spätere Fassung (TASC 07/2025, erste Stufe Ultimate Smoother) ist nicht umgesetzt.
    - ``"roofing"`` (Ehlers 2014): Hochpass ``period`` (``alpha1``-Form mit 0.707), danach Super Smoother ``period2``.
    - ``"decycler"`` (Ehlers 2015): ``x`` minus Hochpass ``period`` (``alpha1``-Form).
    - ``"kalman"``: lokales Niveau (Kalman 1960) mit dem Verhältnis ``q = sigma^2_eta / sigma^2_eps`` (Pflicht, ohne
      Standard); diffuser Start (erster Wert = erster Kurs), ``k = p / (p + 1)``,
      ``a_t = a_{t-1} + k (x_t - a_{t-1})``, ``p_{t+1} = k + q``. Die Verstärkung strebt gegen
      ``(-q + sqrt(q^2 + 4 q)) / 2``; dann ist der Filter eine EMA mit diesem Gewicht. Eine EMA mit Fenster ``n``
      (``alpha = 2 / (n + 1)``) entspricht ``q = alpha^2 / (1 - alpha)``.

    Konstanten (1.414, 3.14159) wie im Code des Erfinders; Winkel in Grad werden im Bogenmaß mit exaktem pi gerechnet. Die Koeffizienten rechnet der Kern in numerisch stabiler Form, die Tiefpässe in Differenzform
    (dieselbe Rekursion; ein konstanter Kurs bleibt Bit für Bit konstant). Start in jedem Abschnitt wie Ehlers 2024
    („CurrentBar < 4“): die ersten drei Zeilen sind bei Tiefpässen der Kurs, bei
    Hoch- und Bandpass 0; die Ausgabe beginnt in der ersten Zeile. ``gauss`` (Pole 2 bis 4) und ``butterworth`` mit 3 Polen rechnen als Kette von Stufen; jede Stufe ist in den ersten drei Zeilen eines Abschnitts gleich ihrer Eingabe (beim ersten Glied der Kurs). Die Ausgabe weicht deshalb in den ersten Zeilen (bei period 20 rund 50 bis 100) von der geschlossenen Rekursion über alle Pole ab. Werte ≤ 0 sind erlaubt. Eingabeform, Handelstage,
    fehlende Werte (jeder Abschnitt läuft neu an) und Hinweise wie bei :func:`indicator_ma`.

    .. indikatoren.tsv: Beginn Argumente indicator_filter
    Args:
        x: Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie ``data``).
        period: Periode in Handelstagen (Grenzperiode bzw. Mitte des Bandpasses); nicht für ``"laguerre"`` und
            ``"kalman"``.
        type: Pflicht: ``"supersmoother"``, ``"butterworth"``, ``"gauss"``, ``"highpass"``, ``"bandpass"``,
            ``"laguerre"``, ``"roofing"``, ``"decycler"``, ``"ultimate"`` oder ``"kalman"``.
        period2: Nur ``"roofing"``: Periode des Super Smoothers nach dem Hochpass.
        poles: Zahl der Pole: ``"gauss"`` 1 bis 4, ``"butterworth"`` 2 oder 3.
        bandwidth: Nur ``"bandpass"``: relative Breite δ, ``bandwidth < period / 8``.
        gamma: Nur ``"laguerre"``: Dämpfung 0 ≤ γ < 1.
        q: Nur ``"kalman"`` (Pflicht): Verhältnis q = σ^2_η / σ^2_ε > 0.
        trading, data, columns, trading_days: Eingabeform und Handelstage wie bei ``indicator_ma``.
    .. indikatoren.tsv: Ende Argumente indicator_filter

    Standards je Typ (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_filter
    type             period                   period2                 poles                  bandwidth                gamma                    q        Quelle
    ---------------  -----------------------  ----------------------  ---------------------  -----------------------  -----------------------  -------  -----------
    "supersmoother"  20 (eigene Festlegung)   –                       –                      –                        –                        –        Ehlers 2013
    "butterworth"    20 (eigene Festlegung)   –                       2 (eigene Festlegung)  –                        –                        –        Ehlers
    "gauss"          20 (eigene Festlegung)   –                       2 (eigene Festlegung)  –                        –                        –        Ehlers
    "highpass"       20 (eigene Festlegung)   –                       –                      –                        –                        –        Ehlers 2024
    "bandpass"       20 (eigene Festlegung)   –                       –                      0.1 (eigene Festlegung)  –                        –        Ehlers 2006
    "laguerre"       –                        –                       –                      –                        0.8 (eigene Festlegung)  –        Ehlers 2004
    "roofing"        48 (eigene Festlegung)   10 (eigene Festlegung)  –                      –                        –                        –        Ehlers 2014
    "decycler"       125 (eigene Festlegung)  –                       –                      –                        –                        –        Ehlers 2015
    "ultimate"       20 (eigene Festlegung)   –                       –                      –                        –                        –        Ehlers 2024
    "kalman"         –                        –                       –                      –                        –                        Pflicht  –

    Bereiche: period: ganze Zahl ≥ 2; period2: ganze Zahl ≥ 2; poles: ganze Zahl ≥ 2 und ≤ 3 (butterworth); ganze Zahl ≥ 1 und ≤ 4 (gauss); bandwidth: Zahl > 0 und < 1; gamma: Zahl ≥ 0 und < 1; q: Zahl > 0.
    .. indikatoren.tsv: Ende indicator_filter

    .. indikatoren.tsv: Beginn Beispiel indicator_filter
    Beispiel::

        import numpy as np, pandas as pd, simlev
        x = 100 + np.cumsum(np.array([0, 0.4, -0.2, 0.7, 0.4, -0.2, 0.7, 0.2, -0.4, 0.8, 0.5, -0.4, 0.3, 0.6, -0.1, 0.2]))
        print(simlev.indicator_filter(x, period=10, type="supersmoother"))
        print(simlev.indicator_filter(x, type="laguerre"))
        print(simlev.indicator_filter(x, type="kalman", q=0.1))
    .. indikatoren.tsv: Ende Beispiel indicator_filter
    """
    return _ind_call("indicator_filter", x, type,
                     {"period": period, "period2": period2, "poles": poles, "bandwidth": bandwidth, "gamma": gamma,
                      "q": q},
                     trading=trading, data=data, columns=columns, trading_days=trading_days)


def indicator_trend_mode(x=None, *, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Hilbert-Trendmodus (Indikatorbibliothek; R ``indicator_trend_mode``).

    Ehlers' Trendmodus (Rocket Science for Traders, 2001; Einzelheiten nach TA-Lib ``HT_TRENDMODE``):
    1 im Trend, 0 im Zyklus. Der Hilbert-Kern (wie :func:`indicator_adaptive_ma` mit ``method = "mama"``)
    misst die Zykluslänge; die Phase der dominanten Schwingung kommt aus der Fourier-Summe über eine Zykluslänge des
    geglätteten Kurses, daraus ``Sine`` und ``LeadSine`` (45° voraus). Trend ist 0 nach einem Kreuzen der beiden
    Linien für eine halbe Zykluslänge und während die Phase im Zyklustempo läuft (0.67 bis 1.5 · 360° / Zykluslänge
    je Zeile); weicht der geglättete Kurs um mindestens 1.5 % von der Instantaneous Trendline ab, ist er 1. Keine
    Parameter. NA vorn 63 (Rückblick von TA-Lib). TA-Lib rechnet mit ``fma`` und anderem Vorlauf; die Werte stimmen
    nach dem Abklingen überein. Eingabeform, Handelstage, fehlende Werte und Hinweise wie bei :func:`indicator_ma`.

    .. indikatoren.tsv: Beginn Argumente indicator_trend_mode
    Args:
        x: Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie ``data``).
        trading, data, columns, trading_days: Eingabeform und Handelstage wie bei ``indicator_ma``.
    .. indikatoren.tsv: Ende Argumente indicator_trend_mode

    .. indikatoren.tsv: Beginn indicator_trend_mode
    Methode    Quelle
    ---------  -----------
    "hilbert"  Ehlers 2001
    .. indikatoren.tsv: Ende indicator_trend_mode

    .. indikatoren.tsv: Beginn Beispiel indicator_trend_mode
    Beispiel::

        import numpy as np, pandas as pd, simlev
        x = 100 + 0.05 * np.arange(1, 201) + 2 * np.sin(np.arange(1, 201) / 3)
        print(simlev.indicator_trend_mode(x))
    .. indikatoren.tsv: Ende Beispiel indicator_trend_mode
    """
    return _ind_call("indicator_trend_mode", x, None, {}, trading=trading, data=data, columns=columns,
                     trading_days=trading_days)


def indicator_cog(x=None, *, n=None, trading=None, data=None, columns=None, trading_days=("auto", "filled", "all")):
    """Center of Gravity (Indikatorbibliothek; R ``indicator_cog``).

    Ehlers' Schwerpunkt-Oszillator (The CG Oscillator, TASC 05/2002; Fassung 2002 nach):
    ``CG_t = -sum_{i=0}^{n-1} (i + 1) C_{t-i} / sum_{i=0}^{n-1} C_{t-i}`` (bei konstantem Kurs ``-(n + 1) / 2``). Ist
    der Nenner 0, bleibt der Vorwert stehen (Ehlers), ohne Vorwert NA. Die Fassung von 2004 (Cybernetic Analysis)
    addiert ``(n + 1) / 2``; die Signallinie ist ``CG_{t-1}``. NA vorn ``n - 1``. Eingabeform, Handelstage, fehlende
    Werte und Hinweise wie bei :func:`indicator_ma`. Der Aufwand wächst mit Zeilen mal Fenster (Laufzeit bei
    :func:`indicator_ma`).

    .. indikatoren.tsv: Beginn Argumente indicator_cog
    Args:
        x: Numerischer Vektor (z. B. Schlusskurse) oder eine Tabelle (dann wie ``data``).
        n: Fenster in Handelstagen (Standard 10, Ehlers).
        trading, data, columns, trading_days: Eingabeform und Handelstage wie bei ``indicator_ma``.
    .. indikatoren.tsv: Ende Argumente indicator_cog

    Standards (Wert des Erfinders, sonst TTR, sonst TA-Lib):

    .. indikatoren.tsv: Beginn indicator_cog
    Methode  n              Quelle
    -------  -------------  -----------
    "cog"    10 (Erfinder)  Ehlers 2002

    Bereiche: n: ganze Zahl ≥ 1.
    .. indikatoren.tsv: Ende indicator_cog

    .. indikatoren.tsv: Beginn Beispiel indicator_cog
    Beispiel::

        import numpy as np, pandas as pd, simlev
        x = 100 + 5 * np.sin(np.arange(1, 41) / 3)
        print(simlev.indicator_cog(x))
    .. indikatoren.tsv: Ende Beispiel indicator_cog
    """
    return _ind_call("indicator_cog", x, None, {"n": n}, trading=trading, data=data, columns=columns,
                     trading_days=trading_days)

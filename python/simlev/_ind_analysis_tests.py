"""Signal-Analyse, statistische Tests und Heatmaps (Gegenstück zu ``r/R/ind_analysis_tests.R``).

- :func:`signal_analysis`  Vorwärtsrenditen je Signalbereich (Regressogramm),
  optional für zwei Signale und je Zeitabschnitt

Diese Datei enthält: _num_vec(), _as_int(), _cut_bins(), _cut_n(), _ana_forward(), _ana_bins(), _SA_TEST,
  _SA_TEST_TEXT, _ana_group_mean(), _poly_lm(), _pct(), SimLevSignalAnalysis(), _numlgl_vec(), _r_minmax(),
  _plot_signal(), _oa_rv().
Hüllen im Modul simlev._ext: src/_ext_ind.cpp (slc_ana_bins, slc_ana_forward, slc_ana_group_mean,
  slc_ana_polyfit); Rechnung in slc_gkx_ctx.cpp, slc_ind_ana.cpp, slc_ind_ana.h (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from ._r.rlist import RList
from ._gnu_util import _dates
from ._ind_util import _is_num_scalar
from ._gnu_util import _ext
from ._idx_backcast import _fill_na
from ._ind_deep_analysis import _key_year, _stats
from ._ind_deep_analysis import _message, _sp
from ._gnu_deep_analysis import _to_date_days
from ._iau_svg import _AnaSvg, _ana_hline, _ana_lines, _ana_panel, _ana_points, _ana_rect, _ana_svg_done
from ._gnu_util import _num_col
from ._ipr_pruefen import chk_col_nofactor, chk_col_type, chk_int1, chk_msg, chk_scalar, chk_stop  # seit 1.6.4
from ._ipr_pruefen import flach_stop  # seit 1.7.0

__all__ = ["signal_analysis", "SimLevSignalAnalysis"]


def _num_vec(x):
    if isinstance(x, pd.Series):
        return x.to_numpy(dtype=np.float64)
    return np.atleast_1d(np.asarray(x, dtype=np.float64)).ravel()


# ═══════════════════════════════════════════════════════════════════════════
# signal_analysis
# ═══════════════════════════════════════════════════════════════════════════

def _as_int(x):
    """``as.integer(x)`` (Abschneiden; ``None``/NaN → ``None``)."""
    if x is None:
        return None
    a = np.atleast_1d(np.asarray(x, dtype=object)).ravel()
    out = []
    for e in a:
        try:
            f = float(e)
        except (TypeError, ValueError):
            out.append(None)
            continue
        out.append(None if math.isnan(f) else int(f))
    return out


def _cut_bins(v, k, br):
    """Bereiche wie ``cutb()`` in ``signal_analysis`` (seit 1.7.0 im Kern, research_vec op 60 Art 1: Grenzen aus
    wenigen Werten bzw. Quantilen, erste -Inf, letzte Inf, Bereiche wie ``cut(include.lowest = TRUE, right = FALSE)``)
    → (Codes 0-basiert, -1 = NA; Level-Namen wie ``cut``)."""
    v = np.asarray(v, dtype=np.float64)
    b = np.zeros(0) if br is None else np.asarray(br, dtype=np.float64).ravel()
    n, nb = v.size, b.size
    o = _oa_rv(1, np.concatenate([v, b]), [n, k, nb], 3 + 2 * n + nb)
    bk = o[2:2 + int(o[1])]
    if o[0] == 1:
        _stats("cut")(v, bk, include_lowest=True, right=False)       # Fehler von cut wie bisher
    lv = [str(c) for c in _stats("cut")(np.zeros(0), bk, include_lowest=True, right=False).categories]   # Beschriftungen
    return o[3 + n + nb:3 + 2 * n + nb].astype(np.int64) - 1, lv


def _cut_n(x, k):
    """``cut(x, k, labels = FALSE)`` (Anzahl gleich breiter Intervalle) → Codes 1..k."""
    f = _stats("cut")
    res = f(np.asarray(x, dtype=np.float64), int(k), labels=False)
    return np.asarray(res, dtype=np.float64)


# seit 1.7.0 im Kern (core/slc_ind_ana.cpp): Stichtage und Vorwärtsrenditen, Bereichstabelle mit Welch- und
# Newey-West-Test, Mittel je Zelle, Polynom
def _ana_forward(px, horizon, step):
    """Stichtage (1-basiert, int32) und Vorwärtsrenditen ``px[t0 + h] / px[t0] - 1`` (``sl_ana_forward``)."""
    from . import _ext
    px = np.ascontiguousarray(px, dtype=np.float64)
    m, _ = _ext.slc_ana_forward(px, int(horizon), int(step), None, None)
    t0 = np.empty(m, dtype=np.int32)
    fwd = np.empty(m, dtype=np.float64)
    _ext.slc_ana_forward(px, int(horizon), int(step), t0, fwd)
    return t0, fwd


def _ana_bins(sig, fwd, code, nlev, horizon, step, day, px, t0, ppy=NA_REAL, regel=0):
    """Bereichstabelle (``sl_ana_bins``): (tab nlev x 10, used, overall 6, spread 3, verfahren, n_nan 4); seit 1.7.1
    ``px`` (Kurse der Handelstage) und ``t0`` (1-basierte Stichtage der Zeilen) für die Regel ``SL_ANA_TAGE``."""
    from . import _ext
    tab = np.empty((10, nlev), dtype=np.float64)
    used = np.zeros(nlev, dtype=np.uint8)
    overall = np.empty(6, dtype=np.float64)
    spread = np.empty(3, dtype=np.float64)
    n_nan = np.zeros(4, dtype=np.int64)
    verf = _ext.slc_ana_bins(np.ascontiguousarray(sig, dtype=np.float64), np.ascontiguousarray(fwd, dtype=np.float64),
                             np.ascontiguousarray(code, dtype=np.int32), int(nlev), int(horizon), int(step),
                             np.ascontiguousarray(day, dtype=np.float64), np.ascontiguousarray(px, dtype=np.float64),
                             np.ascontiguousarray(t0, dtype=np.int32), float(ppy), int(regel), tab, used, overall,
                             spread, n_nan)
    return tab.T, used.astype(bool), overall, spread, verf, n_nan


# Verfahren des Spread-Tests (Code des Kerns sl_ana_bins) und Beschriftung im Druck (seit 1.7.0)
_SA_TEST = {0: "keiner", 1: "welch", 2: "newey_west", 3: "hansen_hodrick"}
_SA_TEST_TEXT = {"keiner": "t", "welch": "Welch-t", "newey_west": "t nach Newey-West",
                 "hansen_hodrick": "t nach Hansen-Hodrick"}


def _ana_group_mean(x, g1, n1, g2, n2):
    """Mittel und Anzahl je Zelle (``sl_ana_group_mean``; Gruppen 1-basiert) → (mean n1 x n2, cnt n1 x n2)."""
    from . import _ext
    mean = np.empty((int(n2), int(n1)), dtype=np.float64)
    cnt = np.empty((int(n2), int(n1)), dtype=np.int64)
    _ext.slc_ana_group_mean(np.ascontiguousarray(x, dtype=np.float64), np.ascontiguousarray(g1, dtype=np.int32),
                            int(n1), np.ascontiguousarray(g2, dtype=np.int32), int(n2), mean, cnt)
    return mean.T, cnt.T


def _poly_lm(df, degree):
    """Polynom-Kleinstquadrate wie ``.sl_poly_fit`` (R): Basis 1, z, ..., z^d mit
    z = (x - mean(x)) / sd(x); r² = 1 - RSS/TSS (seit 1.7.0 im Kern, ``sl_ana_polyfit``). Liefert (Modell, R²)."""
    from . import _ext
    x = np.ascontiguousarray(df["signal"].to_numpy(dtype=np.float64))
    y = np.ascontiguousarray(df["forward"].to_numpy(dtype=np.float64))
    degree = int(degree)
    coef = np.empty(degree + 1, dtype=np.float64)
    fitted = np.empty(x.size, dtype=np.float64)
    basis = np.empty(2, dtype=np.float64)
    r2, _, grad = _ext.slc_ana_polyfit(x, y, degree, coef, fitted, basis)
    names = ["(Intercept)"] + (["z"] if degree >= 1 else []) + ["z^%d" % k for k in range(2, degree + 1)]
    # seit 1.7.0 degree = tatsächlicher Grad (höchste Potenz mit geschätztem Koeffizienten; bis 1.6.6 der verlangte)
    model = {"coefficients": pd.Series(coef, index=names),
             "fitted": fitted, "degree": int(grad),
             "basis": pd.Series([basis[0], basis[1]], index=["center", "scale"], dtype=np.float64)}
    return model, float(r2)


def signal_analysis(data, signal, target, *, horizon=21, step=None, bins=5, breaks=None,
                    signal2=None, bins2=3, splits=1, degree=2):
    """Signal-Analyse: Vorwärtsrenditen je Signalbereich.

    Beantwortet die Frage "Wenn das Signal auf diesem Niveau steht, was passiert danach typischerweise?" -
    unabhängig von einer konkreten Handelsregel. Für jeden Stichtag (Zeile 1, dann alle ``step`` Zeilen) wird die
    Rendite der Zielreihe über die folgenden ``horizon`` Zeilen gemessen (P_t+h / P_t - 1, als Anteil) und nach
    dem Signalwert am Stichtag in Bereiche eingeteilt (Regressogramm). Splits prüfen, ob der Zusammenhang über die
    Zeit stabil ist. Das ist eine Beschreibung vergangener Muster, kein Nachweis einer handelbaren Überrendite.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Zielreihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter
        Kurs oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.

    Spread-Test bei Überlappung (seit 1.7.1):
        Bei ``step < horizon`` ist die Differenz der Bereichsmittel mit einfachen Renditen bis auf den Zinseszins eine
        gewichtete Summe der Tagesrenditen r_j der Zielreihe: ``Differenz = sum_j W_j * r_j``, W_j = Summe der Gewichte
        ``1 / n_oben`` (oberster Bereich) bzw. ``-1 / n_unten`` (unterster Bereich) aller Stichtage, deren Horizont den
        Tag j enthält. Ohne Zusammenhang zwischen Signal und Rendite (Nullhypothese) und bei Tagesrenditen ohne
        Autokorrelation ist ihre Varianz die Summe von W_j^2 * Var(r_j); geschätzt wird sie mit
        ``sum_j W_j^2 * (r_j - rq)^2`` (rq: Mittel der Tagesrenditen der Tage, die in einem Horizont liegen). Das ist
        der Standardfehler 1B von Hodrick (1992), übertragen auf die Differenz zweier Bereichsmittel; er stützt sich auf
        die Tagesrenditen statt auf die wenigen unabhängigen Horizonte der Daten (bis 1.7.0 Hansen-Hodrick-Varianz der
        überlappenden Vorwärtsrenditen: Fehlalarm 6,3 bis 11,5 % bei 1250 Tagen). Ist die Varianz nicht positiv oder
        nicht endlich, rechnet der Test mit Bartlett-Gewichten (``test = "newey_west"``). Gemessen mit simulierten Daten
        (1250 Tage, ``horizon = 21``, ``step`` 5 und 1, 4000 Läufe je Fall, ohne Zusammenhang): Fehlalarm bei 5 % mit
        Signalen unabhängig von den Renditen 4,8 bis 5,9 % (normale Renditen) bzw. 4,7 bis 6,3 % (GARCH), mit Signalen
        aus vergangenen Renditen (Bewertungssignal, 60-Tage-Momentum, Kurs über dem 200-Tage-Mittel) 5,7 bis 7,1 %
        (Welch-Test bei ``step = horizon`` auf denselben Daten 4,7 bis 5,9 %), bei ``horizon = 63`` 4,0 bis 8,4 % (500
        Läufe). Mit Zusammenhang: Überdeckung der wahren Differenz durch das 95-%-Intervall 93,3 bis 97,0 %,
        Trennschärfe 0,3 Punkte unter bis 3,3 Punkte über einem Test mit genau 5 % Fehlalarm. Annahme sind Tagesrenditen
        ohne Autokorrelation: Mit einer Autokorrelation von +0,1 steigt der Fehlalarm auf 7,2 bis 8,0 %, mit -0,1 sinkt
        er auf 2,2 bis 3,1 % (2000 Läufe). Nur simulierte Daten, keine echten Märkte.

    Grenzen der Differenz (seit 1.7.1):
        Bei Signalen, die unabhängig von den Renditen entstehen, trifft die Differenz im Mittel die wahre. Entsteht das
        Signal aus vergangenen Renditen (Bewertungs- oder Momentum-Signal, Kurs über einem gleitenden Mittel), ist die
        Differenz auch ohne jeden Zusammenhang verschoben (in der Studie mit 1250 Tagen um 0,2 bis 0,4 Streuungen, bei
        einem sehr trägen Bewertungssignal um 1,0 bis 1,3); das trifft jeden Test, auch den Welch-Test (dort Fehlalarm
        bis 12 %). Bei Vorzeichenwechsel des Signals (``-x`` statt ``x``) ist die Einteilung nicht spiegelbildlich, wenn
        eine Quantilsgrenze genau auf einen Signalwert fällt (der Wert liegt im oberen, links geschlossenen Bereich);
        Differenz und p sind dann nicht genau das -1-Fache bzw. gleich.

    Args:
        data: DataFrame mit Spalte ``date`` (Klasse Date oder umwandelbar) und der Kursspalte ``target``; optional
            Signalspalten. Die Zeilen werden nach Datum sortiert (Signalvektoren mit), bei doppeltem Datum gilt
            die letzte Zeile (mit Hinweis).
        signal: Spaltenname in ``data`` oder numerischer Vektor der Länge ``nrow(data)``. Der Wert in Zeile t muss
            nur mit Daten bis einschließlich Zeile t berechnet sein (sonst Zukunftsinformation).
            Seit 1.6.4 keine Faktoren (Spalte oder Vektor).
        target: Name der Kursspalte (Niveaus, keine Renditen). Fehlende Kurse werden mit dem letzten bekannten
            Wert fortgeschrieben.
        horizon: Vorwärtshorizont in Zeilen der Daten (ganze Zahl von 1 bis ``nrow(data) - 1``, Standard 21), z.
            B. 21 Handelstage oder 30 Kalendertage.
            Seit 1.6.6: ``horizon`` und ``step`` zählen Handelstage der Zielreihe (Attribut
            ``filled`` von ``data``, ohne ``filled`` die Regel der Indikatoren; Tage ohne Kurs zählen nicht), die
            Annualisierung kommt aus diesen Tagen; bis 1.6.5 Zeilen.
        step: Abstand der Stichtage in Zeilen. ``None`` (Standard) = ``horizon``, die Vorwärtsrenditen überlappen dann
            nicht. Bei ``step < horizon`` überlappen sie: t-Werte und Standardfehler (``se``) je Bereich und über alle
            Stichtage rechnen dann seit 1.7.0 mit Hansen-Hodrick-Gewichten (alle Kreuzprodukte von Stichtagen im Abstand
            bis ``ceiling(horizon / step) - 1`` mit Gewicht 1; ist eine Varianz nicht positiv, mit Bartlett-Gewichten
            nach Newey-West). Liegen alle Stichtage eines Bereichs innerhalb dieses Abstands, ist die Varianz des
            Mittels 0; ``se`` und ``t`` sind dann seit 1.7.1 ``NA`` (mit Warnung). Der Spread-Test rechnet seit 1.7.1
            mit der Varianz der Differenz aus den Tagesrenditen der Zielreihe (Abschnitt „Spread-Test bei Überlappung“)
            und p aus der Normalverteilung. Bis 1.6.6 immer Bartlett-Gewichte, die die Streuung überlappender Renditen
            unterschätzen (Fehlalarm in 12 bis 16 statt 5 % der Läufe).
        bins: Anzahl Bereiche nach Quantilen des Signals (ganze Zahl >= 2, Standard 5). Gleiche Quantilsgrenzen werden
            zusammengefasst (dann weniger Bereiche). Hat das Signal höchstens ``bins`` verschiedene Werte (z. B. 0/1),
            erhält jeder Wert einen eigenen Bereich. Wird ignoriert, wenn ``breaks`` angegeben ist. Die Grenzen sind
            seit 1.7.1 die Quantile (Typ 7) zu den Wahrscheinlichkeiten i / bins, i = 0, ..., bins (bis 1.7.0
            ``seq(0, 1, length.out = bins + 1)``, das z. B. 0.6000000000000001 statt 0.6 ergab, sodass ein umgerechnetes
            Signal wie ``3 * x + 7`` mitunter anders eingeteilt wurde als ``x``).
        breaks: Numerischer Vektor (mindestens 3) streng aufsteigender Bereichsgrenzen in der Einheit des Signals;
            ``None`` (Standard) = Quantile (``bins``). Die erste und letzte Grenze werden durch ``-Inf`` und
            ``Inf`` ersetzt; Bereiche sind links geschlossen, ``[a, b)``.
        signal2, bins2: Optional zweites Signal (Spaltenname oder Vektor wie ``signal``) und die Anzahl seiner
            Quantilsbereiche (Standard 3) für eine 2D-Tabelle. ``None`` (Standard) = keine 2D-Tabelle.
        splits: Anzahl gleich großer Gruppen aufeinanderfolgender Stichtage für die Stabilitätsprüfung (ganze
            Zahl, Standard 1 = keine Aufteilung).
            Seit 1.6.4 eine ganze Zahl ≥ 1.
        degree: Grad der Polynom-Regression ``forward ~ poly(signal, degree)`` (ganze Zahl, Standard 2; 0 =
            keine). Wird nur geschätzt, wenn es mehr als ``degree + 1`` verschiedene Signalwerte gibt.
            Seit 1.6.4 eine ganze Zahl ≥ 0.

    Returns:
        Objekt der Klasse ``SimLevSignalAnalysis``, eine Liste mit

        - ``bins``: DataFrame je (nicht leerem) Bereich: ``bin`` (Intervall als Text), ``from``, ``to`` (kleinster
          und größter Signalwert im Bereich), ``n``, ``mean``, ``median`` (Vorwärtsrendite als Anteil),
          ``win_rate`` (Anteil positiver Renditen), ``sd``, ``t`` (``mean / (sd / sqrt(n))``, bei
          ``step < horizon`` ``mean / se``), ``annualized`` ((1 + mean)^ppy / horizon - 1, Anteil p. a.; ``ppy`` =
          Zeilen je Jahr, geschätzt als ``(nrow(data) - 1)`` / Zeitspanne in Jahren zu 365.25 Tagen) und seit 1.7.0
          ``se`` (Standardfehler des Mittels zum Verfahren von ``t``; Fehlerbalken von ``plot()``).
        - ``overall``: benannter Vektor ``n``, ``mean``, ``median``, ``win_rate``, ``sd``, ``t`` über alle
          Stichtage.
        - ``spread``: benannter Vektor ``difference`` (Mittel oberster minus unterster Bereich, Anteil), ``t`` und ``p``
          (bei ``step >= horizon`` Welch-t-Test mit Freiheitsgraden nach Welch-Satterthwaite, bei ``step < horizon`` t
          mit der Varianz der Differenz aus den Tagesrenditen (seit 1.7.1) und p aus der Normalverteilung, siehe
          Abschnitt „Spread-Test bei Überlappung“; ``NA``, wenn einer der beiden Bereiche höchstens 2 Werte hat oder
          beide konstant sind).
        - ``test``: gerechnetes Verfahren des Spread-Tests (seit 1.7.0): ``"welch"``, ``"hansen_hodrick"`` (bei
          ``step < horizon``; seit 1.7.1 Varianz der Differenz aus den Tagesrenditen), ``"newey_west"`` (Rückfall) oder
          ``"keiner"``; ``print()`` nennt es.
        - ``splits``: Matrix Bereiche x Zeitabschnitte mit der mittleren Vorwärtsrendite (Anteil), Spaltennamen
          "Jahr-Jahr"; ``None`` bei ``splits = 1``.
        - ``table2d``: Liste mit ``mean`` (Matrix Bereich ``signal`` x Bereich ``signal2``, mittlere
          Vorwärtsrendite als Anteil) und ``n`` (Häufigkeiten); ``None`` ohne ``signal2``.
        - ``fit``: Liste mit ``model`` und ``r_squared`` (R^2 = 1 - RSS/TSS); ``None`` ohne Polynom-Glättung.
          ``model`` ist eine Liste mit ``coefficients`` (Basis 1, z, z^2, ... mit z = (signal - Mittel) /
          Standardabweichung), ``fitted`` (angepasste Werte), ``degree`` (seit 1.7.0 der tatsächliche Grad: fallen
          Terme wegen linearer Abhängigkeit aus, kommt eine Warnung, und ``degree`` und ``r_squared`` gehören zum
          kleineren Modell) und ``basis`` (``center``, ``scale``);
          bis 0.10.0 war es ein ``lm``-Objekt mit orthogonalen Polynomen (angepasste Werte und R^2 sind gleich).
        - ``data``: DataFrame der Stichtage mit ``date``, ``signal``, ``forward`` (Anteil), ggf. ``signal2``,
          ``bin``, ggf. ``bin2``.
        - ``horizon``, ``step``, ``target``, ``signal_name``: Einstellungen.

        ``print()`` zeigt die Bereichstabelle in Prozent, ``plot()`` Balken je Bereich (mit +/- 2 Standardfehlern)
        und ein Streudiagramm Signal gegen Vorwärtsrendite.

    Details:
        Eingabe ist ein DataFrame mit Datum, Kursspalte und Signal (Spalte oder Vektor). Stichtage mit fehlendem
        Signal (bzw. fehlendem zweiten Signal) oder fehlender Vorwärtsrendite entfallen; es müssen mindestens 20
        Stichtage bleiben.
        Bleiben weniger, bricht die Funktion ab („zu wenige Stichtage“), z. B. bei ``horizon = step = 63`` und 1250
        Tagen (19 Stichtage).

    Literatur:
        Newey, W. K. & West, K. D. (1987), A simple, positive semi-definite, heteroskedasticity and autocorrelation
        consistent covariance matrix, Econometrica 55(3), 703-708 (Bartlett-Gewichte); Welch, B. L. (1947), The
        generalization of „Student's“ problem when several different population variances are involved,
        Biometrika 34(1-2), 28-35 (Welch-Test); Satterthwaite, F. E. (1946), An approximate distribution of
        estimates of variance components, Biometrics Bulletin 2(6), 110-114 (Freiheitsgrade). Hansen, L. P. &
        Hodrick, R. J. (1980), Forward exchange rates as optimal predictors of future spot rates: An econometric
        analysis, Journal of Political Economy 88(5), 829-853 (Hansen-Hodrick-Gewichte); Hodrick, R. J. (1992),
        Dividend yields and expected stock returns: Alternative procedures for inference and measurement, Review
        of Financial Studies 5(3), 357-386 (Standardfehler 1B; die Übertragung auf die Differenz zweier
        Bereichsmittel ist eigene Herleitung).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1095
        d = pd.DataFrame({"date": pd.date_range("2015-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["mom"] = d["aktien"] / d["aktien"].shift(60) - 1   # 60-Tage-Rendite
        sa = simlev.signal_analysis(d, "mom", "aktien", horizon=21, bins=4, splits=2)
        print(sa["bins"][["bin", "n", "mean"]])
    """
    if not isinstance(data, pd.DataFrame) or "date" not in [str(c) for c in data.columns]:
        chk_stop("b2b.m_signal_analysis")
    chk_col_nofactor(data, "date", "signal_analysis")   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    n = len(data)
    d = _to_date_days(data["date"], "signal_analysis: data$date")
    names = [str(c) for c in data.columns]

    def getcol(v, what, type="logisch_oder_numerisch"):
        if isinstance(v, str) or (isinstance(v, (list, tuple, np.ndarray)) and len(v) and isinstance(np.ravel(v)[0], str)):
            vl = [v] if isinstance(v, str) else [str(e) for e in np.ravel(v)]
            if len(vl) != 1 or vl[0] not in names:
                chk_stop("b2b.m_getcol", what, vl[0], ", ".join(names))
            chk_col_nofactor(data, vl[0], "signal_analysis")
            chk_col_type(data, vl[0], "signal_analysis", type)   # seit 1.6.4 (vorher Kategorie-Codes bzw. Text)
            col = data[vl[0]]
            return _num_col(col) \
                if col.dtype != bool else col.to_numpy(dtype=np.float64)
        # seit 1.6.4: Vektoren nur numerisch oder logisch (keine Tabelle, Matrix, Kategorie oder dict)
        if (isinstance(v, pd.Categorical) or (isinstance(v, pd.Series) and isinstance(v.dtype, pd.CategoricalDtype))):
            chk_stop("faktor", "signal_analysis", what)
        if not _numlgl_vec(v):
            chk_stop("e2.spalte_oder_vektor", "signal_analysis", what)
        a = _num_vec(v) if not isinstance(v, pd.Series) else v.to_numpy(dtype=np.float64)
        if len(a) != n:
            raise ValueError(chk_msg("m.getcol", what, len(a), n))
        return a.astype(np.float64)

    sig = getcol(signal, "signal")
    target = chk_scalar(target)
    if not isinstance(target, str):
        chk_stop("b2b.m_getcol_2")
    px = getcol(target, "target", "numerisch")
    s2all = getcol(signal2, "signal2") if signal2 is not None else None
    from . import _ind_indicators as _ind_ind, _gnu_indicators as _ind_gnu
    fl = _ind_ind._filled(data, target, d)   # vor dem Sortieren (Zeilen von data)
    o = np.argsort(np.where(np.isnan(d), np.inf, d), kind="stable")
    o = o[~np.isnan(d[o])]
    dd = d[o]
    seen = set()
    dup = np.zeros(len(o), dtype=bool)
    for i in range(len(o) - 1, -1, -1):
        if dd[i] in seen:
            dup[i] = True
        seen.add(dd[i])
    if dup.any():
        _message("Hinweis: signal_analysis: %d doppelte Daten; der letzte Wert je Datum wird verwendet." % int(dup.sum()))
    o = o[~dup]
    d, sig, px = d[o], sig[o], px[o]
    flach_stop("signal_analysis", px, [target], kurse=True)   # seit 1.7.0: Zielreihe ohne Schwankung -> Abbruch
    if s2all is not None:
        s2all = s2all[o]
    n = len(o)
    # seit 1.6.6: nur Handelstage der Zielreihe (Kern trading_mask, Modus "auto") mit Kurs;
    # horizon und step zählen Handelstage, ppy aus den Handelstagen (R signal_analysis)
    if fl is not None:
        fl = np.asarray(fl, dtype=bool)[o]
    if n:
        mk, _, _ = _ind_ind._mask(np.ascontiguousarray(px, dtype=np.float64), fl, np.asarray(d, dtype=np.float64),
                              _ind_gnu._MASK["auto"], _ind_gnu._HANDEL["wert"])
        td = mk != 0
        d, sig, px = d[td], sig[td], px[td]
        if s2all is not None:
            s2all = s2all[td]
        n = len(d)
    px = _fill_na(px, "locf", keep_leading=True)
    # seit 1.6.4: ganze Zahlen (vorher z. B. 2.5 abgeschnitten, Text gelesen), Meldung ohne Eingabewert
    horizon, step, bins = chk_scalar(horizon), chk_scalar(step), chk_scalar(bins)

    def int1(v):
        return _is_num_scalar(v) and math.isfinite(float(v)) and float(v) == math.trunc(float(v))
    if not int1(horizon):
        chk_stop("ganz", "signal_analysis", "horizon", "1")
    if step is not None and not (int1(step) and step >= 1):
        chk_stop("b2b.m_int1")
    if not (int1(bins) and bins >= 2):
        chk_stop("b2b.m_int1_2")
    bins2 = chk_int1(bins2, "signal_analysis", "bins2", lo=2)
    splits = chk_int1(splits, "signal_analysis", "splits")
    degree = chk_int1(degree, "signal_analysis", "degree", lo=0)
    hz = _as_int(horizon)
    stp = _as_int(step if step is not None else horizon)
    if len(hz) != 1 or hz[0] is None or hz[0] < 1 or hz[0] >= n:
        raise ValueError(chk_msg("m.int1", n - 1))
    if len(stp) != 1 or stp[0] is None or stp[0] < 1:
        chk_stop("b2b.m_int1")
    horizon, step = hz[0], stp[0]
    if breaks is not None:
        ba = np.atleast_1d(np.asarray(breaks, dtype=object)).ravel()
        okb = (all(_is_num_scalar(e) for e in ba) and len(ba) >= 3)
        if okb:
            bf = ba.astype(np.float64)
            okb = not np.isnan(bf).any() and bool(np.all(np.diff(bf) > 0))
        if not okb:
            chk_stop("b2b.m_int1_3")
        breaks = bf
    if breaks is None:
        bl = np.atleast_1d(np.asarray(bins, dtype=np.float64)).ravel()
        if len(bl) != 1 or math.isnan(bl[0]) or bl[0] < 2:
            chk_stop("b2b.m_int1_2")
    t0, fwd = _ana_forward(px, horizon, step)   # seit 1.7.0 im Kern (1-basierte Stichtage)
    t01 = t0                                     # seit 1.7.1: 1-basiert für den Kern (sl_ana_bins)
    t0 = t0.astype(np.int64) - 1
    s2 = s2all[t0] if s2all is not None else None
    df = pd.DataFrame({"date": d[t0], "signal": sig[t0], "forward": fwd}, index=np.arange(1, len(t0) + 1))
    if s2 is not None:
        df["signal2"] = s2
    cc = ~np.isnan(df.to_numpy(dtype=np.float64)).any(axis=1)
    df = df[cc]
    t0k = t01[cc]                                    # seit 1.7.1: 1-basierte Stichtage der Zeilen für den Kern
    if len(df) < 20:
        raise ValueError(chk_msg("m.int1_2", len(df)))
    sv = df["signal"].to_numpy(dtype=np.float64)
    if len(np.unique(sv)) < 2:
        chk_stop("b2b.m_int1_4")
    codes, lv = _cut_bins(sv, float(np.ravel(bins)[0]) if breaks is None else 0, breaks)
    fw = df["forward"].to_numpy(dtype=np.float64)
    # seit 1.7.0 im Kern (sl_ana_bins): Kennzahlen je Bereich, aller Stichtage und Spread (Welch bzw. bei
    # step < horizon seit 1.7.0 Hansen-Hodrick-Gewichte, Regel 1 des Kerns, Rückfall Bartlett bei nicht positiver
    # Varianz; Lag ceiling(horizon / step) - 1), ppy aus den Handelstagen; seit 1.7.1 (Regeln 4 und 8)
    # Spread-Varianz aus den Tagesrenditen und Varianz eines Mittels relativ 0 -> se und t NA mit Warnung
    bt, used, ov, sp, verf, nn = _ana_bins(sv, fw, codes + 1, len(lv), horizon, step, d, px, t0k, regel=13)
    if nn[3] > 0:
        _sw.warn(chk_msg("c.sa_se_null", "signal_analysis", int(nn[3])))
    cols = ["from", "to", "n", "mean", "median", "win_rate", "sd", "t", "annualized", "se"]   # se seit 1.7.0
    tab = pd.DataFrame({"bin": [lab for lab, u in zip(lv, used) if u], **{c: bt[used, i] for i, c in enumerate(cols)}},
                       columns=["bin"] + cols)
    spread = pd.Series({"difference": sp[0], "t": sp[1], "p": sp[2]}, dtype=np.float64)
    test = _SA_TEST[int(verf)]                       # seit 1.7.0: gerechnetes Verfahren des Spreads
    overall = pd.Series(dict(zip(["n", "mean", "median", "win_rate", "sd", "t"], ov)), dtype=np.float64)
    fit = None
    if degree > 0 and len(np.unique(sv)) > degree + 1:
        model, r2 = _poly_lm(df, int(degree))
        # seit 1.7.0: ausfallende Terme mit Warnung und tatsächlichem Grad (bis 1.6.6 still, degree nannte weiter d)
        if model["degree"] < int(degree):
            _sw.warn(chk_msg("c.sa_polygrad", "signal_analysis", int(degree), model["degree"]))
        fit = {"model": model, "r_squared": float(r2)}
    spl = None
    if splits > 1:
        seg = _cut_n(np.arange(1, len(df) + 1, dtype=np.float64), splits)
        M, _ = _ana_group_mean(fw, codes + 1, len(lv), seg, int(splits))
        dts = df["date"].to_numpy(dtype=np.float64)
        cn = []
        for k in range(1, int(splits) + 1):
            dk = dts[seg == k]
            cn.append("-".join(_key_year(np.array([np.min(dk), np.max(dk)]))))
        spl = pd.DataFrame(M, index=lv, columns=cn)
    t2 = None
    bin2 = None
    if s2 is not None:
        s2v = df["signal2"].to_numpy(dtype=np.float64)
        codes2, lv2 = _cut_bins(s2v, float(bins2), None)
        Mm, Mn = _ana_group_mean(fw, codes + 1, len(lv), codes2 + 1, len(lv2))
        t2 = {"mean": pd.DataFrame(Mm, index=lv, columns=lv2), "n": pd.DataFrame(Mn, index=lv, columns=lv2)}
        bin2 = pd.Categorical.from_codes(codes2, categories=lv2)
    out = pd.DataFrame({"date": _dates(df["date"].to_numpy(dtype=np.float64)), "signal": sv, "forward": fw})
    if s2 is not None:
        out["signal2"] = df["signal2"].to_numpy(dtype=np.float64)
    out["bin"] = pd.Categorical.from_codes(codes, categories=lv)
    if bin2 is not None:
        out["bin2"] = bin2
    return SimLevSignalAnalysis([
        ("bins", tab), ("overall", overall), ("spread", spread), ("test", test), ("splits", spl), ("table2d", t2),
        ("fit", fit),
        ("data", out), ("horizon", horizon), ("step", step), ("target", target),
        ("signal_name", signal if isinstance(signal, str) else "signal")])


def _pct(f, v):
    return [_sp(f, 100 * float(e)) for e in v]


class SimLevSignalAnalysis(RList):
    """Ergebnis von :func:`signal_analysis` (R-Klasse ``SimLevSignalAnalysis``)."""

    r_class = ("SimLevSignalAnalysis",)

    def format(self):
        out = []
        out.append(_sp("Signal-Analyse: %s -> Rendite von '%s' über %d Zeilen (%d Stichtage, Abstand %d)\n\n",
                       self["signal_name"], self["target"], int(self["horizon"]), len(self["data"]), int(self["step"])))
        b = self["bins"]
        tab = pd.DataFrame({
            "Bereich": np.array(b["bin"].tolist(), dtype=object), "n": b["n"].to_numpy(dtype=np.float64),
            "Mittel": np.array(_pct("%.2f %%", b["mean"]), dtype=object),
            "Median": np.array(_pct("%.2f %%", b["median"]), dtype=object),
            "Treffer": np.array(_pct("%.0f %%", b["win_rate"]), dtype=object),
            "t": np.array([_sp("%.2f", float(v)) for v in b["t"]], dtype=object),
            "p. a.": np.array(_pct("%.1f %%", b["annualized"]), dtype=object)})
        out.append(_fmt.print_data_frame(tab, row_names=False) + "\n")
        o = self["overall"]
        out.append(_sp("\nAlle Stichtage: Mittel %.2f %%, Trefferquote %.0f %%\n", 100 * o["mean"], 100 * o["win_rate"]))
        sp = self["spread"]
        # seit 1.7.0 mit dem Namen des gerechneten Tests (bis 1.6.6 immer "Welch-t")
        lab = _SA_TEST_TEXT[self.get("test") or "welch"]
        out.append(_sp("Oberster minus unterster Bereich: %+.2f %% (%s %.2f, p = %.3f)\n",
                       100 * sp["difference"], lab, sp["t"], sp["p"]))
        if self.get("fit") is not None:
            out.append(_sp("Polynom-Glättung: R^2 = %.3f\n", self["fit"]["r_squared"]))
        if self.get("splits") is not None:
            out.append("\nMittelwerte je Zeitabschnitt (Stabilität)\n")
            out.append(_fmt.print_matrix(_fmt.r_round(100 * self["splits"], 2)) + "\n")
        if self.get("table2d") is not None:
            out.append("\nMittelwerte je Bereich beider Signale\n")
            out.append(_fmt.print_matrix(_fmt.r_round(100 * self["table2d"]["mean"], 2)) + "\n")
        txt = "".join(out)
        return txt[:-1] if txt.endswith("\n") else txt


def _numlgl_vec(v) -> bool:
    """R ``is.numeric(v) || is.logical(v)`` ohne Faktor und ohne Dimension (Vektor, Zahl oder Wahrheitswert)."""
    if isinstance(v, pd.Series):
        return v.dtype.kind in "iufb"
    if isinstance(v, np.ndarray):
        return v.ndim <= 1 and v.dtype.kind in "iufb"
    if isinstance(v, (list, tuple)):
        return all(e is None or isinstance(e, (bool, int, float, np.bool_, np.integer, np.floating)) for e in v)
    return isinstance(v, (bool, int, float, np.bool_, np.integer, np.floating))


# ═══════════════════════════════════════════════════════════════════════════
# Grafiken (SVG wie julia/src/ind_analysis_tests.jl; Bausteine `_ana_*` in _iau_svg.py)
# ═══════════════════════════════════════════════════════════════════════════

def _r_minmax(x, op):
    """R's ``min()``/``max()`` für Doubles (NA vor NaN; leer: Warnung, ±Inf) wie Julias ``_rmin``/``_rmax``; seit 1.6.3
    über ``_ind_dependence._rmin``/``_rmax`` (gleiche Regel, ohne Schleife je Element)."""
    from ._ind_dependence import _rmax
    from ._ind_dependence import _rmin
    v = np.asarray(x, dtype=np.float64).ravel()
    if not v.size:
        _sw.warn("no non-missing arguments to %s; returning %s" % (op, "Inf" if op == "min" else "-Inf"))
    return _rmin(v) if op == "min" else _rmax(v)


def _plot_signal(x):
    """``plot.SimLevSignalAnalysis`` (SVG): Balken je Bereich (± 2 Standardfehler) und Streudiagramm.

    Returns:
        :class:`simlev.SimLevPlot`; ``data``: ``bins`` (``bin``, ``mean``, ``lower``, ``upper``: Mittel und
        Mittel ± 2 Standardfehler als Anteil) und ``scatter`` (``signal``, ``forward`` und mit
        Polynom-Glättung ``fitted``).
    """
    from ._iau_svg import _jl_maximum, _jl_minimum
    b = x["bins"]
    nb = len(b)
    mean = b["mean"].to_numpy(dtype=np.float64)
    sd = b["sd"].to_numpy(dtype=np.float64)
    nn = b["n"].to_numpy(dtype=np.float64)
    m = 100 * mean
    se = 100 * (b["se"].to_numpy(dtype=np.float64) if "se" in b else sd / np.sqrt(nn))   # seit 1.7.0 nach dem Verfahren
    lo = m - 2 * se
    hi = m + 2 * se
    fin = np.concatenate([lo, hi, [0.0]])
    fin = fin[np.isfinite(fin)]
    s = _AnaSvg(1000, 460)
    p = _ana_panel(s, 0, 0, 500, 460, (0.5, nb + 0.5), (_jl_minimum(fin), _jl_maximum(fin)),
                   title="Je Signalbereich", xlab="Signalbereich (niedrig -> hoch)",
                   ylab="Mittlere Vorwärtsrendite (%)", xticks=list(range(1, nb + 1)))
    for i in range(1, nb + 1):
        _ana_rect(s, p, i - 0.35, 0.0, i + 0.35, m[i - 1], fill="#2C6E9B")
        _ana_lines(s, p, [i, i], [lo[i - 1], hi[i - 1]], col="#000", lwd=1)
    _ana_hline(s, p, 100 * x["overall"]["mean"], col="#B5562B", dash="5,4")
    dd = x["data"]
    sv = dd["signal"].to_numpy(dtype=np.float64)
    fw = dd["forward"].to_numpy(dtype=np.float64)
    fv = 100 * fw
    q = _ana_panel(s, 500, 0, 500, 460, (_r_minmax(sv, "min"), _r_minmax(sv, "max")),
                   (_r_minmax(fv, "min"), _r_minmax(fv, "max")), title="Streudiagramm", xlab=x["signal_name"],
                   ylab="Vorwärtsrendite (%)")
    _ana_points(s, q, sv, fv)
    sc = {"signal": sv.copy(), "forward": fw.copy()}
    if x.get("fit") is not None:
        fitted = np.asarray(x["fit"]["model"]["fitted"], dtype=np.float64).ravel()
        o = np.argsort(sv, kind="stable")
        _ana_lines(s, q, sv[o], 100 * fitted[o], col="#B5562B", lwd=2)
        sc["fitted"] = fitted.copy()
    _ana_hline(s, q, 0.0)
    se1 = sd / np.sqrt(nn)
    data = {"bins": pd.DataFrame({"bin": np.array([str(v) for v in b["bin"]], dtype=object), "mean": mean.copy(),
                                  "lower": mean - 2 * se1, "upper": mean + 2 * se1}),
            "scatter": pd.DataFrame(sc)}
    return _ana_svg_done(s), data


from ._iau_svg import _plot_method  # noqa: E402

SimLevSignalAnalysis.plot = _plot_method(_plot_signal, "SimLevSignalAnalysis")


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["signal_analysis", "SimLevSignalAnalysis"])


def _oa_rv(art, x, par, nout):
    """Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in
    ``core/slk_iba_verteiler.h``)."""
    from ._gnu_signals_core import research_vec
    return research_vec(60, np.asarray(x, dtype=np.float64).ravel(), [float(art)] + [float(p) for p in par], int(nout))


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)

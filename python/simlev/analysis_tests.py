"""Signal-Analyse, statistische Tests und Heatmaps (Gegenstück zu ``r/R/analysis_tests.R``).

- :func:`signal_analysis`  Vorwärtsrenditen je Signalbereich (Regressogramm),
  optional für zwei Signale und je Zeitabschnitt
- :func:`sharpe_test`      Unterschied zweier Sharpe Ratios (Ledoit & Wolf 2008:
  HAC-Delta-Methode oder Block-Bootstrap)
- :func:`overfit_reality_check`    White (2000) Reality Check und Hansen (2005) SPA
- :func:`sharpe_min_track_record` Mindestlänge einer Historie für eine Sharpe-Aussage
  (Bailey & López de Prado 2012)
- :func:`result_heatmap`   annualisierte (reale) Renditen je Startjahr und
  Haltedauer
"""
from __future__ import annotations

import math
import warnings
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from . import _lib
from ._r.rlist import RList
from .deep_analysis import (
    _da_deflate, _da_series, _dates, _days, _ext, _fill_na, _is_num_scalar,
    _key_year, _match_arg, _message, _sp, _stats,
    _to_date_days,
)
from .svg import (_AnaSvg, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_points, _ana_ramp, _ana_rect,
                  _ana_svg_done)
from ._util import _da_rv, _kal_period_last, _num_col
from .data_prep import _e5_choice  # seit 1.6.4
from ._pruefen import chk_col_nofactor, chk_col_type, chk_int1, chk_max, chk_msg, chk_num1, chk_scalar, chk_stop  # seit 1.6.4
from ._pruefen import SL_MAX_JAHRE, SL_MAX_N  # seit 1.6.4
from ._pruefen import flach_stop  # seit 1.6.7

__all__ = ["signal_analysis", "sharpe_test", "overfit_reality_check", "sharpe_min_track_record", "result_heatmap",
           "SimLevSignalAnalysis", "SimLevRealityCheck", "SimLevHeatmap"]

_NAN = NA_REAL   # R-NA_real_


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


def _num_vec(x):
    if isinstance(x, pd.Series):
        return x.to_numpy(dtype=np.float64)
    return np.atleast_1d(np.asarray(x, dtype=np.float64)).ravel()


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
        e = _kal_period_last(s["date"], frequency) - 1                # seit 1.6.7 im Kern
        d = s["date"][e]
        v = s["value"][e]
    return {"r": _da_rv(9, v, [], max(len(v) - 1, 0)), "date": _dates(d[1:]), "lvl": v, "ldate": _dates(d)}   # op 59 Art 9


def _oa_rv(art, x, par, nout):
    """Übrige Rechnungen von analysis_tests und optimize im Kern (seit 1.6.7, research_vec op 60; Arten in
    ``core/research_core_impl.h``)."""
    from ._signals_core import research_vec
    return research_vec(60, np.asarray(x, dtype=np.float64).ravel(), [float(art)] + [float(p) for p in par], int(nout))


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
    """Bereiche wie ``cutb()`` in ``signal_analysis`` (seit 1.6.7 im Kern, research_vec op 60 Art 1: Grenzen aus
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


def _sa_lrv(a, b, L):
    """Langfristige Kovarianz mit Bartlett-Gewichten (R ``.sa_lrv``, seit 1.6.5; seit 1.6.7 im Kern, research_vec op 11)."""
    from ._signals_core import research_vec
    a = np.atleast_1d(np.asarray(a, dtype=np.float64)).ravel()
    b = np.atleast_1d(np.asarray(b, dtype=np.float64)).ravel()
    return float(research_vec(11, np.concatenate([a, b]), [float(a.size), float(L)], 1)[0])


# seit 1.6.7 im Kern (core/slc_ana.cpp): Stichtage und Vorwärtsrenditen, Bereichstabelle mit Welch- und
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


def _ana_bins(sig, fwd, code, nlev, horizon, step, day, ppy=NA_REAL, regel=0):
    """Bereichstabelle (``sl_ana_bins``): (tab nlev x 10, used, overall 6, spread 3, verfahren, n_nan 3)."""
    from . import _ext
    tab = np.empty((10, nlev), dtype=np.float64)
    used = np.zeros(nlev, dtype=np.uint8)
    overall = np.empty(6, dtype=np.float64)
    spread = np.empty(3, dtype=np.float64)
    n_nan = np.zeros(3, dtype=np.int64)
    verf = _ext.slc_ana_bins(np.ascontiguousarray(sig, dtype=np.float64), np.ascontiguousarray(fwd, dtype=np.float64),
                             np.ascontiguousarray(code, dtype=np.int32), int(nlev), int(horizon), int(step),
                             np.ascontiguousarray(day, dtype=np.float64), float(ppy), int(regel), tab, used, overall,
                             spread, n_nan)
    return tab.T, used.astype(bool), overall, spread, verf, n_nan


# Verfahren des Spread-Tests (Code des Kerns sl_ana_bins) und Beschriftung im Druck (seit 1.6.7)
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
    z = (x - mean(x)) / sd(x); r² = 1 - RSS/TSS (seit 1.6.7 im Kern, ``sl_ana_polyfit``). Liefert (Modell, R²)."""
    from . import _ext
    x = np.ascontiguousarray(df["signal"].to_numpy(dtype=np.float64))
    y = np.ascontiguousarray(df["forward"].to_numpy(dtype=np.float64))
    degree = int(degree)
    coef = np.empty(degree + 1, dtype=np.float64)
    fitted = np.empty(x.size, dtype=np.float64)
    basis = np.empty(2, dtype=np.float64)
    r2, _, grad = _ext.slc_ana_polyfit(x, y, degree, coef, fitted, basis)
    names = ["(Intercept)"] + (["z"] if degree >= 1 else []) + ["z^%d" % k for k in range(2, degree + 1)]
    # seit 1.6.7 degree = tatsächlicher Grad (höchste Potenz mit geschätztem Koeffizienten; bis 1.6.6 der verlangte)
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
        step: Abstand der Stichtage in Zeilen. ``None`` (Standard) = ``horizon``, die Vorwärtsrenditen überlappen
            dann nicht. Bei ``step < horizon`` überlappen sie: t-Werte, Standardfehler (``se``) und der Spread-Test
            rechnen dann seit 1.7.0 mit Hansen-Hodrick-Gewichten (alle Kreuzprodukte von Stichtagen im Abstand bis
            ``ceiling(horizon / step) - 1`` mit Gewicht 1; ist eine Varianz nicht positiv, mit Bartlett-Gewichten nach
            Newey-West) und p aus der Normalverteilung. Bis 1.6.6 immer Bartlett-Gewichte, die die Streuung
            überlappender Renditen unterschätzen (Fehlalarm in 12 bis 16 statt 5 % der Läufe).
        bins: Anzahl Bereiche nach Quantilen des Signals (ganze Zahl >= 2, Standard 5). Gleiche Quantilsgrenzen
            werden zusammengefasst (dann weniger Bereiche). Hat das Signal höchstens ``bins`` verschiedene Werte
            (z. B. 0/1), erhält jeder Wert einen eigenen Bereich. Wird ignoriert, wenn ``breaks`` angegeben ist.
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
        - ``spread``: benannter Vektor ``difference`` (Mittel oberster minus unterster Bereich, Anteil), ``t`` und
          ``p`` (bei ``step >= horizon`` Welch-t-Test mit Freiheitsgraden nach Welch-Satterthwaite, bei
          ``step < horizon`` t mit Hansen-Hodrick-Varianz der Differenz und p aus der Normalverteilung, siehe
          ``step``; ``NA``, wenn einer der beiden Bereiche höchstens 2 Werte hat oder beide konstant sind).
        - ``test``: gerechnetes Verfahren des Spread-Tests (seit 1.7.0): ``"welch"``, ``"hansen_hodrick"``,
          ``"newey_west"`` (Rückfall) oder ``"keiner"``; ``print()`` nennt es.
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
    from . import indicators as _ind
    fl = _ind._filled(data, target, d)   # vor dem Sortieren (Zeilen von data)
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
    flach_stop("signal_analysis", px, [target], kurse=True)   # seit 1.6.7: Zielreihe ohne Schwankung -> Abbruch
    if s2all is not None:
        s2all = s2all[o]
    n = len(o)
    # seit 1.6.6: nur Handelstage der Zielreihe (Kern trading_mask, Modus "auto") mit Kurs;
    # horizon und step zählen Handelstage, ppy aus den Handelstagen (R signal_analysis)
    if fl is not None:
        fl = np.asarray(fl, dtype=bool)[o]
    if n:
        mk, _, _ = _ind._mask(np.ascontiguousarray(px, dtype=np.float64), fl, np.asarray(d, dtype=np.float64),
                              _ind._MASK["auto"], _ind._HANDEL["wert"])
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
    t0, fwd = _ana_forward(px, horizon, step)   # seit 1.6.7 im Kern (1-basierte Stichtage)
    t0 = t0.astype(np.int64) - 1
    s2 = s2all[t0] if s2all is not None else None
    df = pd.DataFrame({"date": d[t0], "signal": sig[t0], "forward": fwd}, index=np.arange(1, len(t0) + 1))
    if s2 is not None:
        df["signal2"] = s2
    cc = ~np.isnan(df.to_numpy(dtype=np.float64)).any(axis=1)
    df = df[cc]
    if len(df) < 20:
        raise ValueError(chk_msg("m.int1_2", len(df)))
    sv = df["signal"].to_numpy(dtype=np.float64)
    if len(np.unique(sv)) < 2:
        chk_stop("b2b.m_int1_4")
    codes, lv = _cut_bins(sv, float(np.ravel(bins)[0]) if breaks is None else 0, breaks)
    fw = df["forward"].to_numpy(dtype=np.float64)
    # seit 1.6.7 im Kern (sl_ana_bins): Kennzahlen je Bereich, aller Stichtage und Spread (Welch bzw. bei
    # step < horizon seit 1.6.7 Hansen-Hodrick-Gewichte, Regel 1 des Kerns, Rückfall Bartlett bei nicht positiver
    # Varianz; Lag ceiling(horizon / step) - 1), ppy aus den Handelstagen
    bt, used, ov, sp, verf, _ = _ana_bins(sv, fw, codes + 1, len(lv), horizon, step, d, regel=1)
    cols = ["from", "to", "n", "mean", "median", "win_rate", "sd", "t", "annualized", "se"]   # se seit 1.6.7
    tab = pd.DataFrame({"bin": [lab for lab, u in zip(lv, used) if u], **{c: bt[used, i] for i, c in enumerate(cols)}},
                       columns=["bin"] + cols)
    spread = pd.Series({"difference": sp[0], "t": sp[1], "p": sp[2]}, dtype=np.float64)
    test = _SA_TEST[int(verf)]                       # seit 1.6.7: gerechnetes Verfahren des Spreads
    overall = pd.Series(dict(zip(["n", "mean", "median", "win_rate", "sd", "t"], ov)), dtype=np.float64)
    fit = None
    if degree > 0 and len(np.unique(sv)) > degree + 1:
        model, r2 = _poly_lm(df, int(degree))
        # seit 1.6.7: ausfallende Terme mit Warnung und tatsächlichem Grad (bis 1.6.6 still, degree nannte weiter d)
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
        # seit 1.6.7 mit dem Namen des gerechneten Tests (bis 1.6.6 immer "Welch-t")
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


# ═══════════════════════════════════════════════════════════════════════════
# sharpe_test
# ═══════════════════════════════════════════════════════════════════════════

def _hac_cov(Y, lag=None):
    """Newey-West-Kovarianz mit Bartlett-Kern (``.hac_cov``)."""
    # seit 1.6.7 im Kern (research_vec op 12); ab trunc(lag) >= T der Abbruch von R
    from ._signals_core import research_vec
    Y = np.asarray(Y, dtype=np.float64)
    if Y.ndim == 1:
        Y = Y.reshape(-1, 1)
    Tn, k = Y.shape
    o = research_vec(12, Y.ravel(order="F"), [float(Tn), float(k), math.nan if lag is None else float(lag)], k * k + 1)
    if o[k * k] == 1:
        raise ValueError("subscript out of bounds")
    return o[:k * k].reshape(k, k, order="F")


def _numlgl_vec(v) -> bool:
    """R ``is.numeric(v) || is.logical(v)`` ohne Faktor und ohne Dimension (Vektor, Zahl oder Wahrheitswert)."""
    if isinstance(v, pd.Series):
        return v.dtype.kind in "iufb"
    if isinstance(v, np.ndarray):
        return v.ndim <= 1 and v.dtype.kind in "iufb"
    if isinstance(v, (list, tuple)):
        return all(e is None or isinstance(e, (bool, int, float, np.bool_, np.integer, np.floating)) for e in v)
    return isinstance(v, (bool, int, float, np.bool_, np.integer, np.floating))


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
    from ._lib import main_stream
    return main_stream(seed, fn)


def _ppy_default(frequency):
    return {"day": 252.0, "week": 52.0, "month": 12.0}[frequency]


def sharpe_test(x, y, *, frequency=("week", "day", "month"), method=("hac", "bootstrap"), B=2000, block=None,
                ppy=None, seed=None, studentize=True, kernel=None, prewhiten=None):
    """Test auf gleiche Sharpe Ratios (Ledoit & Wolf 2008).

    Prüft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, robust gegen Autokorrelation,
    Heteroskedastie und dicke Ränder (Ledoit & Wolf 2008): mit der Delta-Methode und Newey-West-Kovarianz
    (``"hac"``) oder einem Block-Bootstrap der Renditepaare (``"bootstrap"``, seit 1.6.5 studentisiert und zirkulär). Der klassische
    Jobson-Korkie-Test unterstellt Normalverteilung und unabhängige Renditen und ist für Finanzdaten zu
    optimistisch.

    Reihen ohne Schwankung (seit 1.7.0):
        Eine Reihe mit Standardabweichung höchstens 1e-10 je Periode gilt wie bei den übrigen Sharpe-Funktionen als
        ohne Schwankung; die Sharpe Ratio ist dann nicht definiert (Abbruch; bis 1.6.6 nur bei Varianz genau 0).

    Wahl des Verfahrens und entartete Fälle (seit 1.7.0):
        Der Standard ``method = "hac"`` (Delta-Methode mit Newey-West) lehnt bei unruhigen Renditen
        (Volatilitätscluster, schwere Ränder) die Nullhypothese gleicher Sharpe Ratios zu oft ab: in Proben mit
        GARCH-t-Renditen und 120 bis 260 Perioden in 10 bis 11,5 Prozent der Läufe bei nominal 5 Prozent. Der
        studentisierte Bootstrap (``method = "bootstrap"``, Ledoit & Wolf 2008) lag dort bei 5,7 bis 8 Prozent; er ist
        etwa zehnmal langsamer und nur mit ``seed`` wiederholbar. Für solche Daten empfiehlt sich der Bootstrap.
        Identische Reihen und proportionale Reihen (``y = c * x`` mit ``c > 0``, bis auf die Rundung; relativ
        höchstens 1e-12 je Wert) haben dieselbe Sharpe Ratio; der Test ist dann entartet und liefert Differenz 0, ``se
        = 0``, ``z = 0`` und ``p_value = 1`` (proportionale Reihen mit Hinweis; bis 1.6.6 NaN, in Python ein Abbruch).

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
            bis 1.6.4 (bitgleich).
        kernel: Kern der HAC-Kovarianz (seit 1.6.5): "bartlett" (Lag ⌊4 (T/100)^(2/9)⌋) oder "qs" (Quadratic Spectral
            mit automatischer Bandbreite S_T = 1.3221 (α(2) T)^(1/5) nach Andrews 1991 aus AR(1)-Näherungen je
            Moment). ``None`` (Standard) = "bartlett" bei method = "hac" (bitgleich zu 1.6.4 außer 142), "qs" beim
            studentisierten Bootstrap (Standardfehler der Ausgangsstichprobe wie bei Ledoit & Wolf 2008).
        prewhiten: Logisch (seit 1.6.5): Prewhitening mit einem VAR(1) nach Andrews & Monahan (1992). ``None``
            (Standard) = ``False`` bei method = "hac", ``True`` beim studentisierten Bootstrap. Außer bei Bartlett
            ohne Prewhitening (Newey-West wie bisher) rechnet SimLev den Schätzer von Ledoit & Wolf (2008, Abschnitt
            3.1) mit dem Faktor T/(T - 4).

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
        _lib.check_seed(seed, "sharpe_test")
    # seit 1.6.5: studentisierter zirkulärer Block-Bootstrap (Standard), Kern und Prewhitening
    from ._pruefen import chk_bool1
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
        ra = _da_rv(9, va, [], max(len(cl) - 1, 0))                     # seit 1.6.7 im Kern (op 59 Art 9)
        rb = _da_rv(9, vb, [], max(len(cl) - 1, 0))
        common = cl[1:]
        # seit 1.6.7: ppy aus den gemeinsamen Enddaten im Kern (sl_kal_ppy, Regel 0); ohne gemeinsame Enddaten die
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
    # seit 1.6.7 im Kern (sharpe_delta, sharpe_boot in core/research_core_impl.h; bis 1.6.6 hier mit einem Kernaufruf je
    # Wiederholung), wie R: Schwankung, Sharpe Ratios, identische Reihen, Delta-Methode mit HAC-Kovarianz, Standard-block,
    # Bootstrap (studentisiert nach Ledoit & Wolf 2008, Abschnitt 3.2.2; sonst stationär), Skalierung mit sqrt(ppy)
    from ._dependence_core import sharpe_boot, sharpe_delta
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
    if flags & 4:   # seit 1.6.7: proportionale Reihen wie identische (p = 1)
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

    Die SPA-Statistik ist mit ω_k studentisiert, der Streuung von √T d̄_k. Seit 1.6.6 wird ω_k fest aus den Daten
    geschätzt, mit dem Kernschätzer, der zum stationären Bootstrap passt (Autokovarianz zum Lag i mit Gewicht (1 -
    i/T) ρ^i + (i/T) ρ^(T-i), ρ = 1 - 1/block; Politis & Romano 1994), und gilt für die Statistik der Daten und alle
    Wiederholungen gleich (Hansen 2005; Kernschätzer wie in Python arch; arch ab 9.0 studentisiert
    zusätzlich jede Wiederholung, p-Werte daher nicht gleich). Bis 1.6.5 kam ω_k aus der Standardabweichung
    derselben B Bootstrap-Mittel, aus denen auch der p-Wert gezählt wird; die SPA-p-Werte schwankten dadurch mit
    seed etwa doppelt so stark wie bei arch und ändern sich (der Reality Check nicht).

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
        _lib.check_seed(seed, "overfit_reality_check")
    rr = _ext("overfitting", "_of_returns")(x, frequency, dates)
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
    # seit 1.6.7 im Kern (reality_check in core/research_core_impl.h; bis 1.6.6 hier mit einem Kernaufruf je Wiederholung),
    # wie R: D = R - b, colMeans, Standard-block, stationärer Bootstrap, Streuung fest aus den Daten, RC und SPA
    from ._dependence_core import reality_check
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
    """
    _e5_choice(frequency, ("week", "day", "month"), "sharpe_min_track_record", "frequency")   # seit 1.6.4 Prüfung vor match.arg (Meldung auswahl)
    frequency = _match_arg(frequency, ("week", "day", "month"))
    # seit 1.6.4: target endlich, prob in (0, 1), ppy > 0
    target = chk_num1(target, "sharpe_min_track_record", "target")
    prob = chk_num1(prob, "sharpe_min_track_record", "prob", lo=0, hi=1, lo_open=True, hi_open=True)
    ppy = chk_num1(ppy, "sharpe_min_track_record", "ppy", lo=0, lo_open=True, null_ok=True)
    a = _ret_from(x, frequency)
    r = a["r"][np.isfinite(a["r"])]
    # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler wie in R (seit 1.6.7 prüft der Kern
    # die Schwankung)
    if len(r) < 2:
        chk_stop("renditen_entartet", "sharpe_min_track_record")
    if ppy is None:
        if a["date"] is not None:
            # (len(r) - 1) / Spanne der Daten in Jahren seit 1.6.7 im Kern (research_vec op 60 Art 2; Spanne 0 wie in
            # R: Inf, danach prüft der Kern)
            ppy = _oa_rv(2, _days(a["date"]), [len(r)], 1)[0]
        else:
            ppy = _ppy_default(frequency)
    ppy = float(ppy)
    # seit 1.6.7 im Kern (research_vec op 15): Momente, Mindestlänge 1 + (1 - g3 sr + (g4 - 1)/4 sr^2) (z / (sr - sr0))^2
    from ._signals_core import research_vec
    o = research_vec(15, np.asarray(r, dtype=np.float64), [float(target), float(prob), ppy, 1.0], 7)   # Schwelle 1e-10
    if o[0] == 1:
        chk_stop("renditen_entartet", "sharpe_min_track_record")
    return pd.Series(o[1:], index=["sharpe", "periods", "needed_periods", "needed_years", "available_years", "sufficient"],
                     dtype=np.float64)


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
        höchstens um die größte Zeilenlücke der Reihe (höchstens 7 Tage) vor dem 31.12. liegt, bei Handelstagen
        also z. B. der 30.12. Die Daten werden nach Datum sortiert, doppelte Daten wie in ``result_analysis()``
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
    # seit 1.6.7 im Kern (research_vec op 60 Art 3 und 4): Jahresenden (alle Zeilen am 1.1. -> Wert gilt als
    # Jahresende des Vorjahres; Rumpfjahr nach der größten Zeilenlücke; grobe Daten mit Dezemberwert) und Matrix
    d = np.asarray(s["date"], dtype=np.float64)
    m = len(d)
    o = _oa_rv(3, np.concatenate([d, np.asarray(s["filled"], dtype=np.float64), np.asarray(s["value"], dtype=np.float64)]),
               [m, max_years], 2 * m + 6)
    if o[0] == 1:                                                     # ohne Lücken: Warnung von max wie R (seit 1.6.7)
        _sw.warn("no non-missing arguments to max; returning -Inf")
    ny = int(o[1])
    if ny < 1:
        chk_stop("b2b.m_result_heatmap")
    H = int(o[2])
    k = int(o[3])
    h = _oa_rv(4, np.concatenate([o[4:4 + k], o[5 + m:5 + m + k]]), [k, ny, H], ny * H + 5 * H + ny + 1)
    for _ in range(int(h[-1])):                                       # Spalte ohne Wert: Warnungen von min und max wie R
        _sw.warn("no non-missing arguments to min; returning Inf")   # (seit 1.6.7; bis 1.6.6 Fehler von numpy)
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


# ═══════════════════════════════════════════════════════════════════════════
# Grafiken (SVG wie julia/src/analysis_tests.jl; Bausteine `_ana_*` in svg.py)
# ═══════════════════════════════════════════════════════════════════════════

def _r_minmax(x, op):
    """R's ``min()``/``max()`` für Doubles (NA vor NaN; leer: Warnung, ±Inf) wie Julias ``_rmin``/``_rmax``; seit 1.6.3
    über ``dependence._rmin``/``_rmax`` (gleiche Regel, ohne Schleife je Element)."""
    from .dependence import _rmax, _rmin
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
    from .svg import _jl_maximum, _jl_minimum
    b = x["bins"]
    nb = len(b)
    mean = b["mean"].to_numpy(dtype=np.float64)
    sd = b["sd"].to_numpy(dtype=np.float64)
    nn = b["n"].to_numpy(dtype=np.float64)
    m = 100 * mean
    se = 100 * (b["se"].to_numpy(dtype=np.float64) if "se" in b else sd / np.sqrt(nn))   # seit 1.6.7 nach dem Verfahren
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


def _plot_heatmap(x):
    """``plot.SimLevHeatmap`` (SVG): Heatmap Startjahr x Haltedauer (Farbskala bei ± 25 % begrenzt).

    Returns:
        :class:`simlev.SimLevPlot`; ``data``: ``heatmap`` (``start_year``, ``years``, ``value``: gezeichnete
        Zellen, annualisierte Rendite als Anteil wie in ``matrix``).
    """
    from .svg import _jl_maximum, _jl_min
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


from .svg import _plot_method  # noqa: E402

SimLevSignalAnalysis.plot = _plot_method(_plot_signal, "SimLevSignalAnalysis")
SimLevHeatmap.plot = _plot_method(_plot_heatmap, "SimLevHeatmap")


from ._r.base import quiet_fp  # noqa: E402

quiet_fp(globals(), __all__ + ["_hac_cov", "_ret_from"])

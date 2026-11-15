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

import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.fmt import NA_REAL
from . import _ext as _cext
from . import _lib
from ._r.rlist import RList
from ._r.rnum import r_mean, r_median, r_pow, r_pow_vec, r_sd, r_sum, r_var
from .deep_analysis import (
    _col_means, _da_deflate, _da_series, _dates, _days, _ext, _fill_na, _is_num_scalar, _key_isoweek,
    _key_month, _key_year, _last_of_key, _match_arg, _mean_lgl, _message, _quantile, _sp, _stats,
    _to_date_days,
)
from .svg import (_AnaSvg, _ana_hline, _ana_legend, _ana_lines, _ana_panel, _ana_points, _ana_ramp, _ana_rect,
                  _ana_svg_done)
from ._util import _num_col
from .data_prep import _e5_choice  # seit 1.6.4
from ._util import _cagr_q, _pow1m
from ._pruefen import chk_col_nofactor, chk_col_type, chk_int1, chk_max, chk_msg, chk_num1, chk_scalar, chk_stop  # seit 1.6.4
from ._pruefen import SL_MAX_JAHRE, SL_MAX_N  # seit 1.6.4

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
        key = _key_isoweek(s["date"]) if frequency == "week" else _key_month(s["date"])
        e = _last_of_key(key)
        d = s["date"][e]
        v = s["value"][e]
    return {"r": v[1:] / v[:-1] - 1, "date": _dates(d[1:]), "lvl": v, "ldate": _dates(d)}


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


def _cut_quantile_breaks(v, k, br):
    """Grenzen wie ``cutb()`` in ``signal_analysis``."""
    if br is None:
        u = np.unique(v)
        if len(u) <= k:
            br = np.concatenate([[-math.inf], u[1:], [math.inf]])
        else:
            q = _quantile(v, _stats("seq_len_out")(0.0, 1.0, int(math.ceil(k + 1))))
            br = np.array(list(dict.fromkeys(q.tolist())), dtype=np.float64)
    br = np.array(br, dtype=np.float64)
    br[0] = -math.inf
    br[-1] = math.inf
    return br


def _cut(v, br, include_lowest=True, right=False):
    """``cut(v, br, include.lowest, right)`` → (Codes 0-basiert, -1 = NA; Level-Namen)."""
    f = _stats("cut")
    res = f(np.asarray(v, dtype=np.float64), np.asarray(br, dtype=np.float64), include_lowest=include_lowest,
            right=right)
    cat = res if isinstance(res, pd.Categorical) else pd.Categorical(res)
    return np.asarray(cat.codes, dtype=np.int64), [str(c) for c in cat.categories]


def _cut_n(x, k):
    """``cut(x, k, labels = FALSE)`` (Anzahl gleich breiter Intervalle) → Codes 1..k."""
    f = _stats("cut")
    res = f(np.asarray(x, dtype=np.float64), int(k), labels=False)
    return np.asarray(res, dtype=np.float64)


def _st(z):
    n = len(z)
    m = r_mean(z)
    sd = r_sd(z)
    return {"n": float(n), "mean": m, "median": r_median(z), "win_rate": _mean_lgl(z > 0), "sd": sd,
            "t": m / (sd / math.sqrt(n))}


def _sa_lrv(a, b, L):
    """Langfristige Kovarianz mit Bartlett-Gewichten (R ``.sa_lrv``, seit 1.6.5)."""
    n = len(a)
    s = r_sum(a * b)
    for l in range(1, L + 1):
        if l < n:
            s = s + (1 - l / (L + 1)) * (r_sum(a[l:] * b[:n - l]) + r_sum(b[l:] * a[:n - l]))
    return s


def _welch(x, y):
    """Welch-Test wie ``.sl_welch_test`` (R) → (statistic, p.value); p über ``_lib.pt``.
    Bei se = 0 (beide Stichproben konstant) NA."""
    x = np.asarray(x, dtype=np.float64)
    y = np.asarray(y, dtype=np.float64)
    nx, ny = x.size, y.size
    ax = r_var(x) / nx
    ay = r_var(y) / ny
    se2 = ax + ay
    if not math.isfinite(se2) or not se2 > 0:
        return NA_REAL, NA_REAL
    tt = (r_mean(x) - r_mean(y)) / math.sqrt(se2)
    nu = (se2 * se2) / ((ax * ax) / (nx - 1) + (ay * ay) / (ny - 1))
    return tt, 2 * float(_lib.pt(-abs(tt), nu))


def _poly_lm(df, degree):
    """Polynom-Kleinstquadrate wie ``.sl_poly_fit`` (R): Basis 1, z, ..., z^d mit
    z = (x - mean(x)) / sd(x), Lösung über ``_lib.lsfit``; r² = 1 - RSS/TSS. Liefert (Modell, R²)."""
    x = df["signal"].to_numpy(dtype=np.float64)
    y = df["forward"].to_numpy(dtype=np.float64)
    degree = int(degree)
    cx = r_mean(x)
    sx = r_sd(x)
    z = (x - cx) / sx
    X = np.ones((z.size, degree + 1), dtype=np.float64)
    for j in range(degree):
        X[:, j + 1] = X[:, j] * z
    names = ["(Intercept)"] + (["z"] if degree >= 1 else []) + ["z^%d" % k for k in range(2, degree + 1)]
    f = _lib.lsfit(X, y)
    res = f["residuals"]
    d = y - r_mean(y)
    r2 = 1 - r_sum(res * res) / r_sum(d * d)
    model = {"coefficients": pd.Series(np.asarray(f["coefficients"], dtype=np.float64), index=names),
             "fitted": np.asarray(f["fitted.values"], dtype=np.float64), "degree": degree,
             "basis": pd.Series([cx, sx], index=["center", "scale"], dtype=np.float64)}
    return model, float(r2)


def signal_analysis(data, signal, target, *, horizon=21, step=None, bins=5, breaks=None,
                    signal2=None, bins2=3, splits=1, degree=2):
    """Signal-Analyse: Vorwärtsrenditen je Signalbereich.

    Beantwortet die Frage "Wenn das Signal auf diesem Niveau steht, was passiert danach typischerweise?" -
    unabhängig von einer konkreten Handelsregel. Für jeden Stichtag (Zeile 1, dann alle ``step`` Zeilen) wird die
    Rendite der Zielreihe über die folgenden ``horizon`` Zeilen gemessen (P_t+h / P_t - 1, als Anteil) und nach
    dem Signalwert am Stichtag in Bereiche eingeteilt (Regressogramm). Splits prüfen, ob der Zusammenhang über die
    Zeit stabil ist. Das ist eine Beschreibung vergangener Muster, kein Nachweis einer handelbaren Überrendite.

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
            dann nicht.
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
          ``win_rate`` (Anteil positiver Renditen), ``sd``, ``t`` (``mean / (sd / sqrt(n))``) und ``annualized``
          ((1 + mean)^ppy / horizon - 1, Anteil p. a.; ``ppy`` = Zeilen je Jahr, geschätzt als ``(nrow(data) -
          1)`` / Zeitspanne in Jahren zu 365.25 Tagen).
        - ``overall``: benannter Vektor ``n``, ``mean``, ``median``, ``win_rate``, ``sd``, ``t`` über alle
          Stichtage.
        - ``spread``: benannter Vektor ``difference`` (Mittel oberster minus unterster Bereich, Anteil), ``t`` und
          ``p`` (Welch-t-Test mit Freiheitsgraden nach Welch-Satterthwaite; ``NA``, wenn einer der beiden Bereiche
          höchstens 2 Werte hat oder beide konstant sind).
        - ``splits``: Matrix Bereiche x Zeitabschnitte mit der mittleren Vorwärtsrendite (Anteil), Spaltennamen
          "Jahr-Jahr"; ``None`` bei ``splits = 1``.
        - ``table2d``: Liste mit ``mean`` (Matrix Bereich ``signal`` x Bereich ``signal2``, mittlere
          Vorwärtsrendite als Anteil) und ``n`` (Häufigkeiten); ``None`` ohne ``signal2``.
        - ``fit``: Liste mit ``model`` und ``r_squared`` (R^2 = 1 - RSS/TSS); ``None`` ohne Polynom-Glättung.
          ``model`` ist eine Liste mit ``coefficients`` (Basis 1, z, z^2, ... mit z = (signal - Mittel) /
          Standardabweichung), ``fitted`` (angepasste Werte), ``degree`` und ``basis`` (``center``, ``scale``);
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
    if s2all is not None:
        s2all = s2all[o]
    n = len(o)
    # seit 1.6.6: nur Handelstage der Zielreihe (Kern trading_mask, Modus "auto") mit Kurs;
    # horizon und step zählen Handelstage, ppy aus den Handelstagen (R signal_analysis)
    if fl is not None:
        fl = np.asarray(fl, dtype=bool)[o]
    if n:
        mk, _, _ = _ind._mask(np.ascontiguousarray(px, dtype=np.float64), fl, np.asarray(d, dtype=np.float64),
                              _ind._MASK["auto"])
        td = (mk != 0) & ~np.isnan(px)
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
    t0 = np.arange(0, n - horizon, step, dtype=np.int64)
    fwd = px[t0 + horizon] / px[t0] - 1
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
    ppy = (n - 1) / (float(d[-1] - d[0]) / 365.25)

    def ann(m):
        return _pow1m(m, ppy / horizon)

    codes, lv = _cut(sv, _cut_quantile_breaks(sv, float(np.ravel(bins)[0]) if breaks is None else 0, breaks))
    fw = df["forward"].to_numpy(dtype=np.float64)
    rows = []
    for j, lab in enumerate(lv):
        sel = codes == j
        if not sel.any():
            continue
        z = fw[sel]
        st = _st(z)
        rows.append({"bin": lab, "from": float(np.min(sv[sel])), "to": float(np.max(sv[sel])), **st,
                     "annualized": ann(r_mean(z))})
    tab = pd.DataFrame(rows, columns=["bin", "from", "to", "n", "mean", "median", "win_rate", "sd", "t", "annualized"])
    lo = fw[codes == 0]
    hi = fw[codes == len(lv) - 1]
    if len(lo) > 2 and len(hi) > 2:
        tstat, pval = _welch(hi, lo)
    else:
        tstat = pval = _NAN
    spread = pd.Series({"difference": r_mean(hi) - r_mean(lo), "t": tstat, "p": pval}, dtype=np.float64)
    overall = pd.Series(_st(fw), dtype=np.float64)
    # seit 1.6.5: bei step < horizon Newey-West-Standardfehler (Bartlett, Lag ceiling(horizon / step) - 1)
    if step < horizon:
        L = int(math.ceil(horizon / step)) - 1

        def zb(j):
            z = np.zeros(len(fw))
            sel = codes == j
            z[sel] = fw[sel] - r_mean(fw[sel])
            return z
        tv = tab["t"].to_numpy(dtype=np.float64).copy()
        r = 0
        for j in range(len(lv)):
            if not (codes == j).any():
                continue
            z = zb(j)
            nb = float(tab["n"].iloc[r])
            tv[r] = float(tab["mean"].iloc[r]) / math.sqrt(_sa_lrv(z, z, L) / nb ** 2)
            r += 1
        tab["t"] = tv
        z0 = fw - overall["mean"]
        overall["t"] = overall["mean"] / math.sqrt(_sa_lrv(z0, z0, L) / float(len(fw)) ** 2)
        if len(lo) > 2 and len(hi) > 2:
            zh = zb(len(lv) - 1)
            zl = zb(0)
            v = (_sa_lrv(zh, zh, L) / float(len(hi)) ** 2 + _sa_lrv(zl, zl, L) / float(len(lo)) ** 2 -
                 2 * _sa_lrv(zh, zl, L) / (float(len(hi)) * len(lo)))
            tt = spread["difference"] / math.sqrt(v)
            spread["t"] = tt
            spread["p"] = 2 * float(np.asarray(_lib.pnorm(-abs(tt))).ravel()[0])
    fit = None
    if degree > 0 and len(np.unique(sv)) > degree + 1:
        model, r2 = _poly_lm(df, int(degree))
        fit = {"model": model, "r_squared": float(r2)}
    spl = None
    if splits > 1:
        seg = _cut_n(np.arange(1, len(df) + 1, dtype=np.float64), splits)
        M = np.full((len(lv), int(splits)), _NAN)
        dts = df["date"].to_numpy(dtype=np.float64)
        cn = []
        for k in range(1, int(splits) + 1):
            for j in range(len(lv)):
                z = fw[(seg == k) & (codes == j)]
                M[j, k - 1] = r_mean(z) if len(z) else _NAN
            dk = dts[seg == k]
            cn.append("-".join(_key_year(np.array([np.min(dk), np.max(dk)]))))
        spl = pd.DataFrame(M, index=lv, columns=cn)
    t2 = None
    bin2 = None
    if s2 is not None:
        s2v = df["signal2"].to_numpy(dtype=np.float64)
        codes2, lv2 = _cut(s2v, _cut_quantile_breaks(s2v, float(bins2), None))
        Mm = np.full((len(lv), len(lv2)), _NAN)
        Mn = np.zeros((len(lv), len(lv2)), dtype=np.int64)
        for i in range(len(lv)):
            for j in range(len(lv2)):
                z = fw[(codes == i) & (codes2 == j)]
                Mn[i, j] = len(z)
                if len(z):
                    Mm[i, j] = r_mean(z)
        t2 = {"mean": pd.DataFrame(Mm, index=lv, columns=lv2), "n": pd.DataFrame(Mn, index=lv, columns=lv2)}
        bin2 = pd.Categorical.from_codes(codes2, categories=lv2)
    out = pd.DataFrame({"date": _dates(df["date"].to_numpy(dtype=np.float64)), "signal": sv, "forward": fw})
    if s2 is not None:
        out["signal2"] = df["signal2"].to_numpy(dtype=np.float64)
    out["bin"] = pd.Categorical.from_codes(codes, categories=lv)
    if bin2 is not None:
        out["bin2"] = bin2
    return SimLevSignalAnalysis([
        ("bins", tab), ("overall", overall), ("spread", spread), ("splits", spl), ("table2d", t2), ("fit", fit),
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
        out.append(_sp("Oberster minus unterster Bereich: %+.2f %% (Welch-t %.2f, p = %.3f)\n",
                       100 * sp["difference"], sp["t"], sp["p"]))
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

def _crossprod(A, B=None):
    """``.sl_crossprod`` (slc-Matrixprodukt)."""
    r = _lib.crossprod(A) if B is None else _lib.crossprod(A, B)
    return np.asarray(r.to_numpy() if isinstance(r, pd.DataFrame) else r, dtype=np.float64)


def _matprod(A, B):
    """``%m%`` (slc-Matrixprodukt)."""
    r = _lib.matmul(A, B)
    return np.asarray(r.to_numpy() if isinstance(r, pd.DataFrame) else r, dtype=np.float64)


def _hac_cov(Y, lag=None):
    """Newey-West-Kovarianz mit Bartlett-Kern (``.hac_cov``)."""
    Y = np.asarray(Y, dtype=np.float64)
    Tn = Y.shape[0]
    if lag is None:
        lag = math.floor(4 * r_pow(Tn / 100, 2 / 9))
    Yc = Y - _col_means(Y)[None, :]
    S = _crossprod(Yc) / Tn
    for l in range(1, int(lag) + 1):
        G = _crossprod(Yc[l:Tn, :], Yc[0:Tn - l, :]) / Tn
        S = S + (1 - l / (lag + 1)) * (G + G.T)
    return S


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


def _boot_idx(n, m, L, stream):
    """``.sl_boot_idx_stationary(n, m, L, stream)`` als 0-basierte Indizes."""
    from ._lib_models import boot_idx_stationary
    return boot_idx_stationary(n, m, L, stream=stream).astype(np.int64) - 1


def _ppy_default(frequency):
    return {"day": 252.0, "week": 52.0, "month": 12.0}[frequency]


def _sr(r):
    return r_mean(r) / r_sd(r)


def _st_hac(Y, kernel, prewhiten):
    """Langfristkovarianz für sharpe_test (R ``.st_hac``, seit 1.6.5): Bartlett ohne Prewhitening
    wie bisher (Newey-West), sonst Schätzer nach Ledoit & Wolf (2008, Abschnitt 3.1) im Kern (research_vec op 8)."""
    if kernel == "bartlett" and not prewhiten:
        return _hac_cov(Y)
    Y = np.asarray(Y, dtype=np.float64)
    T, k = Y.shape
    from ._signals_core import research_vec
    o = research_vec(8, Y.ravel(order="F"), [float(T), float(k), 2.0 if kernel == "qs" else 1.0, 1.0 if prewhiten else 0.0],
                     k * k + 2)
    if o[k * k] == 1:
        chk_stop("b2b.st_prewhiten", "sharpe_test")
    if o[k * k] == 2:
        chk_stop("b2b.st_bandbreite", "sharpe_test")
    return np.asarray(o[:k * k], dtype=np.float64).reshape((k, k), order="F")


def sharpe_test(x, y, *, frequency=("week", "day", "month"), method=("hac", "bootstrap"), B=2000, block=None,
                ppy=None, seed=None, studentize=True, kernel=None, prewhiten=None):
    """Test auf gleiche Sharpe Ratios (Ledoit & Wolf 2008).

    Prüft, ob sich die Sharpe Ratios zweier Strategien unterscheiden, robust gegen Autokorrelation,
    Heteroskedastie und dicke Ränder (Ledoit & Wolf 2008): mit der Delta-Methode und Newey-West-Kovarianz
    (``"hac"``) oder einem Block-Bootstrap der Renditepaare (``"bootstrap"``, seit 1.6.5 studentisiert und zirkulär). Der klassische
    Jobson-Korkie-Test unterstellt Normalverteilung und unabhängige Renditen und ist für Finanzdaten zu
    optimistisch.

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
            Aufrufe liefern dann verschiedene Ergebnisse. ``set.seed()`` wirkt nicht.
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
        ra = va[1:] / va[:-1] - 1 if len(cl) > 1 else np.zeros(0)
        rb = vb[1:] / vb[:-1] - 1 if len(cl) > 1 else np.zeros(0)
        common = cl[1:]
        if ppy is None:
            ppy = (len(common) - 1) / ((max(common) - min(common)) / 365.25)
    else:
        if len(a["r"]) != len(b["r"]):
            raise ValueError(chk_msg("m.sharpe_test", len(a["r"]), len(b["r"])))
        ra, rb = a["r"], b["r"]
        if ppy is None:
            ppy = _ppy_default(frequency)
    ok = np.isfinite(ra) & np.isfinite(rb)
    ra, rb = ra[ok], rb[ok]
    Tn = len(ra)
    if Tn < 10:
        raise ValueError(chk_msg("m.sharpe_test_2", Tn))
    for k, v in (("x", ra), ("y", rb)):
        if r_sd(v) == 0:
            chk_stop("b2b.m_sharpe_test_2", k)
    ppy = float(ppy)
    d0 = _sr(ra) - _sr(rb)
    names = ["sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high", "n"]
    if np.array_equal(ra, rb):
        return pd.Series([_sr(ra) * math.sqrt(ppy), _sr(rb) * math.sqrt(ppy), 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, float(Tn)],
                         index=names, dtype=np.float64)
    if method == "hac" or stud:
        # seit 1.6.5: Schwankung über die Abweichungen vom Mittel
        mu = [r_mean(ra), r_mean(rb)]
        g = [r_mean(ra * ra), r_mean(rb * rb)]
        v1 = r_pow(r_mean((ra - mu[0]) ** 2), 1.5)
        v2 = r_pow(r_mean((rb - mu[1]) ** 2), 1.5)
        grad = np.array([g[0] / v1, -g[1] / v2, -0.5 * mu[0] / v1, 0.5 * mu[1] / v2], dtype=np.float64)
        Psi = _st_hac(np.column_stack([ra, rb, ra * ra, rb * rb]), kernel, prewhiten)
        q = _matprod(_matprod(grad.reshape(1, 4), Psi), grad.reshape(4, 1))
        se = math.sqrt(float(q.ravel()[0]) / Tn)
        z = d0 / se
        p = 2 * float(_lib.pnorm(-abs(z)))
        qq = float(_lib.qnorm(0.975))
        ci = [d0 + (-1 * qq) * se, d0 + (1 * qq) * se]
    if stud:
        # seit 1.6.5: studentisierter zirkulärer Block-Bootstrap nach Ledoit & Wolf (2008,
        # Abschnitt 3.2.2, Bemerkung 3.2; Gl. 7-9), R: gleicher Weg
        if block is None:
            block = max(2.0, float(_fmt.r_round(r_pow(Tn, 1 / 3))))
        if block > Tn:
            chk_stop("b2.st_block", "sharpe_test", Tn)
        # seit 1.6.5: mindestens 4 Blöcke (l = floor(T / b) >= 4), sonst ist die 4x4-Block-Kovarianz singulär
        if 4 * block > Tn:
            chk_stop("pf2.st_bloecke", "sharpe_test", Tn // 4, Tn)
        S = _main_stream(seed, "sharpe_test")
        from ._signals_core import research_vec
        from ._lib_models import boot_idx_block
        par = [float(Tn), float(block)]
        dk = float(research_vec(9, np.concatenate([ra, rb]), par, 2)[0])
        ds = np.empty(int(B))
        nz = 0
        for i in range(int(B)):
            kk = boot_idx_block(Tn, Tn, int(block), True, stream=S).astype(np.int64) - 1
            o = research_vec(9, np.concatenate([ra[kk], rb[kk]]), par, 2)
            if np.isnan(o[0]) or not (o[1] > 0):
                nz += 1
                ds[i] = _NAN
                continue
            ds[i] = abs(float(o[0]) - dk) / float(o[1])
        if nz:
            chk_stop("b2.st_var0", "sharpe_test", nz, int(B))
        p = (int(np.sum(ds >= abs(dk) / se)) + 1) / (int(B) + 1)
        q95 = float(_quantile(ds, [0.95])[0])
        ci = [d0 + (-1 * q95) * se, d0 + (1 * q95) * se]
    elif method == "bootstrap":
        if block is None:
            block = max(2.0, float(_fmt.r_round(r_pow(Tn, 1 / 3))))

        if block > Tn:                                   # seit 1.6.5
            chk_stop("b2.st_block", "sharpe_test", Tn)
        S = _main_stream(seed, "sharpe_test")
        db = np.empty(int(B))
        nz = 0
        for i in range(int(B)):
            k = _boot_idx(Tn, Tn, block, S)
            if r_sd(ra[k]) == 0 or r_sd(rb[k]) == 0:
                nz += 1
                db[i] = _NAN
                continue
            db[i] = _sr(ra[k]) - _sr(rb[k])
        if nz:
            chk_stop("b2.st_var0", "sharpe_test", nz, int(B))
        se = r_sd(db)
        z = d0 / se
        p = _mean_lgl(np.abs(db - d0) >= abs(d0))
        ci = list(_quantile(db, [0.025, 0.975]))
    k = math.sqrt(ppy)
    return pd.Series([_sr(ra) * k, _sr(rb) * k, d0 * k, se * k, z, p, ci[0] * k, ci[1] * k, float(Tn)],
                     index=names, dtype=np.float64)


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
    Wiederholungen gleich (Hansen 2005; Kern wie Python arch). Bis 1.6.5 kam ω_k aus der Standardabweichung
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
            liefern dann verschiedene Ergebnisse. ``set.seed()`` wirkt nicht.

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
    D = R - b[:, None]
    Tn, K = D.shape
    fbar = _col_means(D)
    if block is None:
        block = max(2.0, float(_fmt.r_round(r_pow(Tn, 1 / 3))))

    S = _main_stream(seed, "overfit_reality_check")
    Fb = np.empty((int(B), K))
    D = np.ascontiguousarray(D, dtype=np.float64)
    DF = np.ascontiguousarray(D.ravel(order="F"))   # seit 1.6.4 spaltenweise (bis 1.6.3 zeilenweise, langsamer)
    for i in range(int(B)):   # colMeans(D[idx, ]) im Kern ohne Zeilenkopie (seit 1.6.3; dieselbe Summenfolge)
        idx = np.ascontiguousarray(_boot_idx(Tn, Tn, block, S), dtype=np.int64)
        if Tn and K:
            _cext.slc_r_colsums_idx(DF, Tn, K, 1, Tn, idx, 0, False, True, Fb[i])
        else:
            Fb[i] = _col_means(D[idx, :])
    sq = math.sqrt(Tn)
    # seit 1.6.6: Streuung fest aus den Daten, Kernschätzer passend zum stationären
    # Bootstrap (wie Python arch; Kern research_vec op 10); bis 1.6.5 Standardabweichung derselben B Bootstrap-Mittel
    from ._signals_core import research_vec
    kv = research_vec(10, DF, [Tn, K, block], K)
    om = np.maximum(np.sqrt(kv / Tn), 1e-12) * sq
    V = float(np.max(sq * fbar))
    Vb = np.max(sq * (Fb - fbar[None, :]), axis=1)
    p_rc = _mean_lgl(Vb >= V)
    Tspa = max(float(np.max(sq * fbar / om)), 0.0)
    from ._r import libm as _libm
    thr = -np.sqrt(om * om / Tn * 2 * float(_libm.log(_libm.log(float(Tn)))))

    def spa_p(gv):
        Z = Fb - gv[None, :]
        Ts = np.maximum(np.max((sq * Z) / om[None, :], axis=1), 0.0)
        return _mean_lgl(Ts >= Tspa)

    jbest = int(np.argmax(fbar))
    return SimLevRealityCheck([
        ("p_rc", p_rc), ("p_spa", spa_p(fbar * (fbar >= thr))), ("p_spa_lower", spa_p(np.maximum(fbar, 0))),
        ("p_spa_upper", spa_p(fbar)), ("best", cn[jbest]), ("mean_excess", pd.Series(fbar, index=cn)),
        ("n", Tn), ("k", K), ("B", int(B))])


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
    # seit 1.6.4: entartete Renditen (weniger als zwei, alle gleich) sind ein Fehler wie in R
    if len(r) < 2 or not r_sd(r) > 0:
        chk_stop("renditen_entartet", "sharpe_min_track_record")
    if ppy is None:
        if a["date"] is not None:
            dd = _days(a["date"])
            ppy = (len(r) - 1) / ((float(np.max(dd)) - float(np.min(dd))) / 365.25)
        else:
            ppy = _ppy_default(frequency)
    ppy = float(ppy)
    m = r_mean(r)
    sdv = r_sd(r)
    sr = m / sdv
    sr0 = target / math.sqrt(ppy)
    z = (r - m) / sdv
    g3 = r_mean(r_pow_vec(z, 3.0))   # Kern, je Element r_pow1 wie r_pow
    g4 = r_mean(r_pow_vec(z, 4.0))
    if sr <= sr0:
        need = math.inf
    else:
        qq = float(_lib.qnorm(prob)) / (sr - sr0)
        need = 1 + (1 - g3 * sr + (g4 - 1) / 4 * (sr * sr)) * (qq * qq)
    nr = len(r)
    return pd.Series([sr * math.sqrt(ppy), float(nr), need, need / ppy, nr / ppy, float(nr >= need)],
                     index=["sharpe", "periods", "needed_periods", "needed_years", "available_years", "sufficient"],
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
    d = s["date"]
    # seit 1.6.5: alle Zeilen am 1.1. -> Wert gilt als Jahresende des Vorjahres
    jan1 = len(d) > 1 and all(t == "01-01" for t in _fmt.format_date(_dates(np.asarray(d)), "%m-%d"))
    dt = np.asarray(d, dtype=np.float64) - 1.0 if jan1 else d
    yr = np.array([int(k) for k in _key_year(dt)], dtype=np.int64)
    m = len(yr)
    e = list(_last_of_key(list(yr)))
    keep = np.concatenate([[True], ~s["filled"][1:]])
    gaps = np.diff(d[keep])
    tol = min(7.0, float(np.max(gaps)))
    dec31 = float(_days(np.array(["%04d-12-31" % yr[-1]], dtype="datetime64[D]"))[0])
    # seit 1.6.5: Haltedauer nach Kalenderjahren, grobe Daten mit Dezemberwert (R result_heatmap)
    coarse = gaps.size > 0 and float(r_median(gaps)) > 7
    annual = len(set(int(y) for y in yr)) == m
    last_ok = dec31 - dt[m - 1] < tol
    v = s["value"]
    if coarse and not annual:
        mons = _fmt.format_date(_dates(np.asarray([d[i] for i in e])), "%m")
        ok = [int(mm) == 12 for mm in mons]
    else:
        ok = [True] * (len(e) - 1) + [bool(last_ok)]
    ye = [int(yr[i]) for i, o in zip(e, ok) if o]
    ve = [float(v[i]) for i, o in zip(e, ok) if o]
    if not coarse and _fmt.format_date(_dates(d[:1]), "%m-%d")[0] == "01-01":
        ye = [int(yr[0]) - 1] + ye
        ve = [float(v[0])] + ve
    ny = (max(ye) - min(ye)) if ye else 0
    if ny < 1:
        chk_stop("b2b.m_result_heatmap")
    years = list(range(min(ye), min(ye) + ny + 1))
    base = [_NAN] * (ny + 1)
    for yv, vv in zip(ye, ve):
        base[yv - years[0]] = vv
    H = int(min(max_years, ny))
    M = np.full((ny, H), _NAN)
    for i in range(ny):
        for h in range(1, min(H, ny - i) + 1):
            if not (math.isnan(base[i]) or math.isnan(base[i + h])):
                M[i, h - 1] = _cagr_q(base[i + h] / base[i], h)
    Mdf = pd.DataFrame(M, index=[str(y) for y in years[1:]], columns=[str(h) for h in range(1, H + 1)])
    mins, meds, maxs, neg, cnt = [], [], [], [], []
    for j in range(H):
        c = M[:, j]
        c = c[~np.isnan(c)]
        mins.append(float(np.min(c)))
        meds.append(r_median(c))
        maxs.append(float(np.max(c)))
        neg.append(_mean_lgl(c < 0))
        cnt.append(float(len(c)))
    summ = pd.DataFrame({"years": np.arange(1, H + 1, dtype=np.int64), "min": mins, "median": meds, "max": maxs,
                         "share_negative": neg, "n": cnt}, index=[str(h) for h in range(1, H + 1)])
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
        warnings.warn("no non-missing arguments to %s; returning %s" % (op, "Inf" if op == "min" else "-Inf"))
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
    se = 100 * sd / np.sqrt(nn)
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

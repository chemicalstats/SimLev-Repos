"""Taktische Allokation über zeitvariable Zielgewichte (Gegenstück zu ``r/R/por_tactical.R``).

Gewichts-Erzeuger (liefern ein :class:`SimLevWeights`: ``DataFrame(date, Asset…)``
mit dem Zielgewicht, das nach Schlusskurs des Tages bekannt ist):

Diese Datei enthält:
  _mean_int()  ``mean`` eines logischen/ganzzahligen Vektors (long double Summe / n).
  _setdiff()
  _fmt1()  ``format(x)`` (Skalar oder Vektor; Elemente mit gemeinsamer Breite).
  _datefmt1()  ``format(<Date>)`` eines Tages (float).
  _wmat()  Gewichtsmatrix (float) einer SimLevWeights ohne ``date``.
  _period_last()
  _hold_rows_m()  ``.hold_rows`` auf einer Matrix (seit 1.7.0 im Kern ``sl_kal_hold``).
  print_SimLevWeights()
  plot_SimLevWeights()  ``plot.SimLevWeights``: Zielgewichte als gestapelte Flächen über der Zeit (SVG).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._r import fmt as _fmt
from ._r.rnum import r_mean_int, r_rowsums as _rowsums
from ._iau_svg import _alloc_c, _alloc_ramp, _esc, _jl_str
from ._tak_util import _dates
from ._aus_util import _days
from ._por_util import _kal_hold
from ._ueb_util import _kal_period_last
from ._kon_data_prep import _to_date
from ._tak_util import _unique
from ._por_util import _colmeans
from ._ipr_pruefen import chk_stop


__all__ = ["SimLevWeights", "print_SimLevWeights", "plot_SimLevWeights"]


def _mean_int(x):
    """``mean`` eines logischen/ganzzahligen Vektors (long double Summe / n)."""
    a = np.asarray(x).ravel().astype(np.int64)
    if a.size == 0:
        return _NAN
    return r_mean_int(a)


def _setdiff(a, b):
    b = set(b)
    return _unique([x for x in a if x not in b])


def _fmt1(x):
    """``format(x)`` (Skalar oder Vektor; Elemente mit gemeinsamer Breite)."""
    r = _fmt.format(x)
    if isinstance(r, str):
        return [r]
    return [str(s) for s in (r.to_list() if isinstance(r, pd.Series) else list(r))]


def _datefmt1(day):
    """``format(<Date>)`` eines Tages (float)."""
    s = _fmt.format(_dates([day]))
    return s if isinstance(s, str) else str(list(s)[0])


# ═══════════════════════════════════════════════════════════════════════════
# SimLevWeights
# ═══════════════════════════════════════════════════════════════════════════

class SimLevWeights(pd.DataFrame):
    """Zielgewichte (R-Klasse ``SimLevWeights``): ``DataFrame`` mit ``date`` und je
    Anlage einer Spalte Zielgewicht (Anteil, Zeilensumme 1). Attribute in ``attrs``
    (``source``, je nach Erzeuger ``regime``, ``scores``, ``decision_rows``,
    ``exposure``, ``volatility``, ``state``, ``thresholds``, ``failed_dates``).
    ``print()`` zeigt Mittel, Minimum, Maximum und letztes Gewicht in Prozent sowie
    die Zahl der Wechsel, ``plot()`` die Gewichte als gestapelte Flächen."""

    r_class = ("SimLevWeights", "data.frame")

    @property
    def _constructor(self):
        return SimLevWeights

    def format(self):
        if len(self.columns) < 1 or str(self.columns[0]) != "date" or len(self) == 0:
            return pd.DataFrame.__repr__(pd.DataFrame(self))
        try:
            return print_SimLevWeights(self, _return=True)
        except Exception:  # noqa: BLE001 - Teilmengen ohne Gewichtsstruktur
            return pd.DataFrame.__repr__(pd.DataFrame(self))

    def __repr__(self):
        return self.format()

    def __str__(self):
        return self.format()

    def _repr_html_(self):  # pragma: no cover - Jupyter
        return "<pre>%s</pre>" % self.format()


def _wmat(w, cols=None):
    """Gewichtsmatrix (float) einer SimLevWeights ohne ``date``."""
    cols = list(w.columns[1:]) if cols is None else cols
    return np.column_stack([np.asarray(w[c], dtype=np.float64) for c in cols]) if cols else np.zeros((len(w), 0))


def _period_last(dates, every):
    """``.period_last``: 1-basierte Zeilen am Ende jeder Periode (seit 1.7.0 im Kern ``sl_kal_period_last``)."""
    if every not in ("day", "week", "month", "quarter", "year"):
        chk_stop("b2b.m_period_last")
    z = _days(_to_date(dates, "date")) if not (isinstance(dates, np.ndarray) and dates.dtype.kind == "f") else dates
    return _kal_period_last(z, every)


def _hold_rows_m(n, rows, M):
    """``.hold_rows`` auf einer Matrix (seit 1.7.0 im Kern ``sl_kal_hold``)."""
    return _kal_hold(n, rows, M)


# ═══════════════════════════════════════════════════════════════════════════
# print / plot
# ═══════════════════════════════════════════════════════════════════════════

def print_SimLevWeights(x, _return=False):  # noqa: N802 - R-Name
    """``print.SimLevWeights``: Mittel, Minimum, Maximum und letztes Gewicht in Prozent,
    Zahl der Wechsel, bei Volatilitätssteuerung die Phasenanteile."""
    cols = [str(c) for c in x.columns[1:]]
    W = _wmat(x, cols)
    nr = W.shape[0]
    ch = _rowsums(np.abs(W[1:, :] - W[:-1, :])) > 1e-9 if nr > 1 else np.zeros(0, dtype=bool)
    src = x.attrs.get("source")
    dts = np.asarray(x["date"])
    lines = ["SimLev-Zielgewichte (%s): %d Tage, %s bis %s, %d Wechsel" % (
        "" if src is None else src, nr, _datefmt1(_days(dts[:1])[0]), _datefmt1(_days(dts[nr - 1:nr])[0]),
        int(ch.sum()))]
    m = np.vstack([_colmeans(W), W.min(axis=0), W.max(axis=0), W[nr - 1, :]])
    mr = _fmt.r_round(100 * m, 1)
    lines.append(_fmt.print_matrix(pd.DataFrame(np.asarray(mr, dtype=np.float64),
                                                index=["Mittel", "Min", "Max", "Zuletzt"], columns=cols)))
    st = x.attrs.get("state")
    if st is not None:
        st = np.asarray(st)
        lines.append("")
        lines.append(_fmt.sprintf("Volatilitätsphasen (Anteil der Tage): niedrig %.0f %%, normal %.0f %%, "
                                  "hoch %.0f %%", 100 * _mean_int(st == -1), 100 * _mean_int(st == 0),
                                  100 * _mean_int(st == 1)))
    txt = "\n".join(lines)
    if _return:
        return txt
    print(txt)
    return x


def plot_SimLevWeights(x, width=900, height=420, main="Zielgewichte"):  # noqa: N802 - R-Name
    """``plot.SimLevWeights``: Zielgewichte als gestapelte Flächen über der Zeit (SVG).

    Liefert ``(svg, data)`` mit ``data["weights"]`` (``date`` und je Anlage eine Spalte, Anteile);
    über ``x.plot()`` bzw. ``simlev.plot(x)`` entsteht daraus ein ``SimLevPlot``.
    """
    cols = [str(c) for c in x.columns[1:]]
    W = _wmat(x, cols)
    d = np.atleast_1d(np.asarray(_to_date(x["date"], "date"))).astype("datetime64[D]")
    t = _days(d)
    L, R, T, B = 60.0, 140.0, 40.0, 40.0
    pw = width - L - R
    ph = height - T - B
    t0, t1 = float(np.min(t)), float(np.max(t))
    if t1 == t0:
        t1 = t0 + 1

    def px(v):
        return L + pw * (v - t0) / (t1 - t0)

    def py(v):
        return T + ph * (1 - v)
    cl = _alloc_ramp(len(cols))
    out = ["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%s\" height=\"%s\" viewBox=\"0 0 %s %s\" "
           "font-family=\"sans-serif\">" % (_jl_str(width), _jl_str(height), _jl_str(width), _jl_str(height)),
           "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>",
           "<text x=\"%s\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">%s</text>"
           % (_jl_str(L + pw / 2), _esc(main))]
    cum = np.zeros(len(t))
    # seit 1.6.4 die Koordinatentexte zwischengespeichert: x einmal je Tag, y einmal je Höhe
    # (gleicher Text: dieselbe Rechnung; +0 und -0 ergeben dieselbe Höhe)
    xs = [_alloc_c(px(t[i])) for i in range(len(t))]
    yc = {}

    def ys(v):
        r = yc.get(v)
        if r is None:
            r = yc[v] = _alloc_c(py(v))
        return r
    for j in range(len(cols)):
        lo = cum.copy()
        w = W[:, j]
        cum = cum + np.where(np.isfinite(w), w, 0.0)
        up = " ".join("%s,%s" % (xs[i], ys(cum[i])) for i in range(len(t)))
        dn = " ".join("%s,%s" % (xs[i], ys(lo[i])) for i in reversed(range(len(t))))
        out.append("<polygon points=\"%s %s\" fill=\"%s\" stroke=\"none\"/>" % (up, dn, cl[j]))
    for v in (0.0, 0.25, 0.5, 0.75, 1.0):
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"end\" font-size=\"11\">%s</text>"
                   % (_jl_str(L - 6), _alloc_c(py(v) + 4), _jl_str(v)))
    for y in dict.fromkeys((d.astype("datetime64[Y]").astype(np.int64) + 1970).tolist()):   # = _jl_unique für int
        z = float(np.datetime64(y - 1970, "Y").astype("datetime64[D]").astype(np.int64))
        if z < t0 or z > t1:
            continue
        out.append("<text x=\"%s\" y=\"%s\" text-anchor=\"middle\" font-size=\"11\">%d</text>"
                   % (_alloc_c(px(z)), _jl_str(T + ph + 16), y))
    out.append("<text x=\"16\" y=\"%s\" font-size=\"12\" transform=\"rotate(-90 16 %s)\" text-anchor=\"middle\">"
               "Gewicht</text>" % (_jl_str(T + ph / 2), _jl_str(T + ph / 2)))
    for j, c in enumerate(cols):
        yy = T + j * 18
        out.append("<rect x=\"%s\" y=\"%s\" width=\"12\" height=\"12\" fill=\"%s\"/>" % (_jl_str(L + pw + 12), _jl_str(yy), cl[j]))
        out.append("<text x=\"%s\" y=\"%s\" font-size=\"11\">%s</text>"
                   % (_jl_str(L + pw + 30), _jl_str(yy + 10), _esc(c)))
    out.append("</svg>")
    svg = "\n".join(out) + "\n"
    data = {"weights": pd.DataFrame({"date": d, **{c: W[:, j] for j, c in enumerate(cols)}})}
    return svg, data


# plot.SimLevWeights (SVG, ``SimLevPlot``) wie Julias ``_plot_method(plot_SimLevWeights, "SimLevWeights")``
from ._iau_svg import _plot_method  # noqa: E402

SimLevWeights.plot = _plot_method(plot_SimLevWeights, "SimLevWeights")

# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), [
    "SimLevWeights", "print_SimLevWeights", "plot_SimLevWeights", "_period_last", "_rowsums",
    "_colmeans"
])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._gnu_tactical import _NAN  # noqa: E402

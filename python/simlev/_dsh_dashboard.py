"""Dashboard-Grafiken für SimLev-Ergebnisse (Gegenstück zu dsh_plot_dashboard.R) als abhängigkeitsfreies SVG.

Prüfungen, Meldungen, Beschriftungen und alle berechneten Werte (``_dashboard_returns``,
Kennzahlentexte, Monatsrenditen, rollierende Renditen und Korrelationen, Vergleichstabelle)
entsprechen SimLev 0.5.0. Nur das Zeichnen (Basisgrafik in R) ist wie in der Julia-Fassung
(``julia/src/dsh_dashboard.jl``) als SVG nachgebaut; Schriftgrößen und Ränder sind angenähert.
``plot_dashboard`` liefert ein :class:`simlev._iau_svg.SimLevPlot` mit den dargestellten Daten je
Panel in ``data``. Hier stehen die Datenfunktionen und Panels; die Zeichenhilfen kommen aus
``_iau_svg.py`` (Abschnitt „Stil Dashboard“).
"""
from __future__ import annotations

import math
import sys
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from typing import Any

import numpy as np

from ._ipr_pruefen import chk_msg   # seit 1.6.5
from ._r.rformat import r_sprintf
from ._r.rnum import NA_REAL
from ._sim_util import _na as _isnan
from . import _ext as _cext
from ._iau_svg import (SimLevPlot, _MONATE_KURZ, _Canvas, _Panel, _alpha, _area, _check_svg_file, _col, _col2rgba,
                  _date_ticks, _decimate, _empty_panel, _frame, _line, _polyline, _px, _py, _r_ramp_rgb, _r_range, _rect,
                  _c, _svg, _svg_close, _svg_open, _svgcol, _svgop, _text, _title, _to_days,
                  _write_svg, _yaxis, r_pretty)
from ._r.rformat import r_format1

__all__ = ["plot_dashboard", "export_dashboard", "r_pretty"]

DEFAULT_COLORS = {
    "primary": "#2E86AB",      # Blau
    "secondary": "#A23B72",    # Violett
    "positive": "#06A77D",     # Grün
    "negative": "#D62246",     # Rot
    "neutral": "#6C757D",      # Grau
    "background": "#F8F9FA",   # Hellgrau
    "grid": "#E9ECEF",         # Gitterlinien
}
_ALL_PANELS = ("performance", "drawdown", "distribution", "rolling", "monthly", "stats", "correlation", "comparison")
_DEFAULT_PANELS = ("performance", "drawdown", "distribution", "rolling", "monthly", "stats")


# ── Hilfen ───────────────────────────────────────────────────────────────────

def _pruef_compare_tage(compare, x):
    """compare über dieselben Tage (seit 1.7.0; R ``.pruef_compare_tage``): erster Tag mit anderem Datum als Fehler."""
    a = np.asarray(_get(compare, "dates")).astype("datetime64[D]")
    b = np.asarray(_get(x, "dates")).astype("datetime64[D]")
    k = np.flatnonzero(a != b)
    if k.size:
        from ._kon_util import fmt_date
        _stop(chk_msg("b9.compare_tage", int(k[0]) + 1, fmt_date(int(a[k[0]].astype(np.int64))),
                      fmt_date(int(b[k[0]].astype(np.int64)))))

def _stop(msg: str):
    raise ValueError(msg)


def _get(x: Any, name: str) -> Any:
    """``x$name`` (``None``, wenn das Element fehlt)."""
    try:
        return x[name]
    except (KeyError, TypeError, IndexError):
        return getattr(x, name, None)


def _len(v: Any) -> int:
    if v is None:
        return 0
    if np.isscalar(v):
        return 1
    try:
        return len(v)
    except TypeError:
        return 1


def _is_true(v: Any) -> bool:
    """``isTRUE(v)``."""
    return isinstance(v, (bool, np.bool_)) and bool(v)


def _dash_custom_layout(n: int) -> np.ndarray:
    """``.dash_custom_layout``: 1-2 Panels in einer Zeile, sonst 2 Spalten mit bis zu 4 Zeilen;
    freie Felder 0 (leer)."""
    nr = (1, 1, 2, 2, 3, 3, 4, 4)[n - 1]
    nc = math.ceil(n / nr)
    return np.array(list(range(1, n + 1)) + [0] * (nr * nc - n), dtype=int).reshape(nr, nc)


# ── Farben ──────────────────────────────────────────────────────────────────
def _check_colors(colors: Any) -> dict:
    if colors is None:
        return dict(DEFAULT_COLORS)
    names = None
    if isinstance(colors, dict):
        names = list(colors.keys())
        items = list(colors.items())
    else:
        import pandas as pd
        if isinstance(colors, pd.Series):
            names = [str(k) for k in colors.index]
            items = list(zip(names, colors.tolist()))
    if names is None or not names or any(k == "" for k in names):   # seit 1.6.4 leer wie R ein Fehler
        _stop(chk_msg("c.m_plot_simlevresult_4", ", ".join(DEFAULT_COLORS)))
    unk = [k for k in dict.fromkeys(names) if k not in DEFAULT_COLORS]
    if unk:
        _stop(chk_msg("c.m_plot_simlevresult_5", ", ".join("'%s'" % k for k in unk), ", ".join(DEFAULT_COLORS)))

    def ok(v: Any) -> bool:
        if isinstance(v, (list, tuple, np.ndarray)):
            if len(v) != 1:
                return False
            v = v[0]
        if v is None or isinstance(v, (bool, np.bool_)):
            return False
        if isinstance(v, (float, np.floating)) and math.isnan(v):
            return False
        if not isinstance(v, (str, int, float, np.integer, np.floating)):
            return False
        try:
            _col2rgba(v)
        except (ValueError, TypeError):
            return False
        return True

    bad = [(k, v) for k, v in items if not ok(v)]
    if bad:
        _stop(chk_msg("c.m_plot_simlevresult_6", ", ".join("'%s'" % k for k, v in bad)))   # seit 1.6.4 nur die Namen
    out = dict(DEFAULT_COLORS)
    for k, v in items:
        out[k] = v[0] if isinstance(v, (list, tuple, np.ndarray)) else v
    return out


# ── Berechnete Daten ────────────────────────────────────────────────────────
def _dashboard_returns(x: Any) -> dict:
    """``.dashboard_returns``: Tagesrenditen wie in ``simulation()`` (einzahlungsbereinigt, aus
    ``twr_index``), aufgefüllte Tage ausgeschlossen, Beobachtungen je Jahr, Sparplan-Kennung,
    Einzahlungssumme und zeitgewichteter Index (ältere Ergebnisse: aus ``report$flows``)."""
    w = np.asarray(_get(x, "worth"), dtype=float).ravel()
    n = w.size
    report = _get(x, "report") or {}
    # Zahlungen je Tag als Summe über die Anlagen (andere Länge als n: keine) und Sparplan-Kennung älterer Ergebnisse
    # seit 1.7.0 im Kern (dsh_flows_tag); unpassende Längen (ungleich und nicht 1, nur in von Hand
    # veränderten Ergebnissen) seit 1.7.0 mit der Meldung c.dash_flows in allen Sprachen (bis 1.6.6 Fehler von numpy)
    fl = [np.asarray(_get(a, "flows"), dtype=float).ravel() for a in report.values()]
    _chk_flows([f.size for f in fl])
    x_oz = np.concatenate(fl) if fl else np.zeros(0)
    x_oz = np.ascontiguousarray(np.asarray(x_oz, dtype=np.float64).ravel())
    oz = np.empty(int(n + 2))
    _cext.dsh_flows_tag(x_oz, float(n), float(len(fl)), np.asarray([f.size for f in fl], dtype=np.float64), oz)
    flows = oz[:n]
    twr_x = _get(x, "twr_index")
    has_twr = _len(twr_x) == n
    # seit 1.7.0 im Kern (aus_twr): Tagesrenditen aus twr_index bzw. alter Form, Einzahlungssumme, Index
    tw = np.asarray(twr_x, dtype=float).ravel() if has_twr else np.zeros(0)
    nr = max(n - 1, 0)
    o = np.empty(nr + 2 * n)
    _cext.aus_twr(np.ascontiguousarray(np.concatenate([w, flows, tw]), dtype=np.float64), float(n), 1.0, float(tw.size), 1.0,
                 1.0, o)
    all_r = o[:nr]
    fx = _get(x, "filled")
    filled = np.asarray(fx, dtype=bool).ravel() if _len(fx) == n else np.zeros(n, dtype=bool)
    r = all_r[~filled[1:]] if n >= 1 else all_r
    dates = _get(x, "dates")
    # Perioden je Jahr (seit 1.7.0 sl_kal_ppy, Regel 1: Renditen ohne aufgefüllte Tage je Jahr der Spanne)
    ppy = 365.25
    if dates is not None and n >= 2 and r.size:
        from ._kon_util import _kal_ppy
        dd = np.asarray(dates).astype("datetime64[D]").astype(np.int64).astype(np.float64)
        p = float(_kal_ppy(dd, np.concatenate([[0], (~filled[1:]).astype(np.int32)]).astype(np.int32), 1))
        if p > 0 and p != math.inf:
            ppy = p
    ef = _get(x, "external_flows")
    if ef is not None:
        ext = _is_true(ef)
    else:
        ext = bool(oz[n] == 1)
    inv = _get(x, "invested")
    invested = np.asarray(inv, dtype=float) if _len(inv) == n else o[nr:nr + n]
    twr = np.asarray(twr_x, dtype=float) if has_twr else o[nr + n:]
    return {"all_returns": all_r, "returns": r, "ppy": ppy, "external_flows": bool(ext),
            "invested": invested, "twr_index": twr}


def _chk_flows(sizes: list[int]) -> None:
    """Längen der Zahlungen je Anlage: zusammenfassbar wie bisher (der Reihe nach gleich oder 1; Prüfung im Kern,
    dsh_flows_ok), sonst seit 1.7.0 die Meldung c.dash_flows wie R und Julia (bis 1.6.6 Fehler von numpy)."""
    o_fo = np.empty(1)
    _cext.dsh_flows_ok(np.asarray(list(sizes), dtype=np.float64), o_fo)
    if not o_fo[0]:
        _stop(chk_msg("c.dash_flows", ", ".join(str(k) for k in sizes)))


def _format_amount(x: Any, signif3: bool = False) -> list[str]:
    """``format_amount``: Beträge in Tsd. bzw. Mio. (Achsenwerte exakt, Endwert mit 3 Stellen; seit 1.6.5 erreicht der
    gerundete Betrag 1000, die nächste Einheit). Einheit und Stellen seit 1.7.0 aus dem Kern (dsh_amount);
    seit 1.7.0 erscheint ein fehlender Betrag als „NA“, ein unendlicher als „Inf Mio.“ (bis 1.6.6 Abbruch)."""
    z = np.atleast_1d(np.asarray(x, dtype=float)).ravel()
    n = z.size
    o = np.empty(int(4 * n))
    _cext.dsh_amount(np.ascontiguousarray(np.asarray(z, dtype=np.float64).ravel()), 1.0 if signif3 else 0.0, o)
    out = []
    for i in range(n):
        if o[3 * n + i] == 1:
            out.append("NA")
            continue
        u = o[2 * n + i]
        out.append(r_sprintf("%.*f", int(o[n + i]), o[i]) + (" Mio." if u == 2 else (" Tsd." if u == 1 else "")))
    return out


def _dates_of(x: Any, n: int) -> np.ndarray:
    d = _get(x, "dates")
    if d is None:
        return np.arange(1, n + 1).astype("datetime64[D]")
    return np.asarray(d).astype("datetime64[D]")


def _tot_ret(r: Any) -> float:
    """Gesamtrendite (mit Sparplan aus dem zeitgewichteten Index); seit 1.7.0 im Kern (dsh_total_return)."""
    f = _dashboard_returns(r)
    w = np.asarray(_get(r, "worth"), dtype=float)
    o_tr = np.empty(1)
    _cext.dsh_total_return(1.0 if f["external_flows"] else 0.0, float(f["twr_index"][-1]), float(w[0]),
                           float(w[-1]), o_tr)
    return float(o_tr[0])


def _ann_vol(r: Any) -> float:
    """Volatilität p. a. (sd mal Wurzel der Perioden je Jahr); seit 1.7.0 im Kern (dsh_ann_vol)."""
    sd = _get(r, "statistics")["sd"]
    if _isnan(sd):
        return NA_REAL                     # seit 1.6.4 NA wie R und Julia („NA%“; bis 1.6.3 NaN)
    o_av = np.empty(1)
    _cext.dsh_ann_vol(float(sd), float(_dashboard_returns(r)["ppy"]), o_av)
    return float(o_av[0])


def _max_r(v: Any) -> float:
    """``max(v)`` wie R (Kern, dsh_max_r)."""
    x_mx = np.asarray(v, dtype=float).ravel()
    x_mx = np.ascontiguousarray(np.asarray(x_mx, dtype=np.float64).ravel())
    o_mx = np.empty(2)
    _cext.dsh_max_r(x_mx, o_mx)
    return float(o_mx[0])


def _stats_sections(x: Any, compare: Any = None) -> dict[str, list[str]]:
    """Texte des Kennzahlen-Panels (Abschnitt → Zeilen) wie in R."""
    dash = _dashboard_returns(x)
    ext = dash["external_flows"]
    st = _get(x, "statistics")
    worth = np.asarray(_get(x, "worth"), dtype=float)
    n_days = worth.size
    dd = np.asarray(_get(x, "drawdowns"), dtype=float)
    inv = _get(x, "invested")
    if _len(inv) == n_days:
        # Startkapital: invested[1] ohne die Zahlungen des Starttags (seit 1.7.0 im Kern, dsh_start_capital)
        f0 = [float(np.asarray(_get(a, "flows"), dtype=float)[0]) if _len(_get(a, "flows")) == n_days else 0.0
              for a in (_get(x, "report") or {}).values()]
        x_sc = np.ascontiguousarray(np.asarray(np.asarray(f0, dtype=float), dtype=np.float64).ravel())
        o_sc = np.empty(1)
        _cext.dsh_start_capital(x_sc, float(np.asarray(inv, dtype=float)[0]), o_sc)
        start = r_sprintf("Startkapital: %.2f EUR", float(o_sc[0]))
    else:
        start = r_sprintf("Depotwert Starttag: %.2f EUR", float(worth[0]))
    depot = [start, r_sprintf("Endwert: %.2f EUR", float(worth[-1]))]
    if ext:
        depot.append(r_sprintf("Eingezahlt: %.2f EUR", float(dash["invested"][-1])))
    depot.append("Dauer: %d Tage" % n_days)
    stats = {
        "Rendite": [
            r_sprintf("CAGR (geldgew.): %+.2f%%" if ext else "CAGR: %+.2f%%", _get(x, "cagr") * 100),
            r_sprintf("TTWROR: %+.2f%%", _get(x, "ttwror") * 100),
            r_sprintf("Gesamtrendite (TWR): %+.2f%%" if ext else "Gesamtrendite: %+.2f%%", _tot_ret(x) * 100),
        ],
        "Risiko": [
            r_sprintf("Max. Drawdown (TWR): %.2f%%" if ext else "Max. Drawdown: %.2f%%", _max_r(dd) * 100),
            r_sprintf("Volatilität je Tag: %.2f%%", st["sd"] * 100),
            r_sprintf("Volatilität p. a.: %.2f%%", _ann_vol(x) * 100),
        ],
        "Renditeprofil": [
            r_sprintf("Sharpe Ratio: %.2f", st["sharpe"]),
            r_sprintf("Schiefe: %.2f", st["skewness"]),
            r_sprintf("Wölbung: %.2f", st["kurtosis"]),
        ],
        "Depot": depot,
    }
    if compare is not None:
        stats["Vergleich"] = [
            r_sprintf("Diff. CAGR: %+.2f%%", (_get(x, "cagr") - _get(compare, "cagr")) * 100),
            r_sprintf("Diff. Gesamtrendite: %+.2f%%", (_tot_ret(x) - _tot_ret(compare)) * 100),
            r_sprintf("Diff. Volatilität: %+.2f%%", (_ann_vol(x) - _ann_vol(compare)) * 100),
        ]
    return stats


def _comparison_rows(x: Any, compare: Any, colors: dict | None = None) -> list[dict]:
    """Zeilen des Panels „Strategievergleich“: Kennzahl, Werte, Differenz und deren Farbe."""
    col = colors or DEFAULT_COLORS
    ext_any = _dashboard_returns(x)["external_flows"] or _dashboard_returns(compare)["external_flows"]
    metrics = ["CAGR (MWR)" if ext_any else "CAGR", "Max. DD (TWR)" if ext_any else "Max. DD", "Volatilität", "Sharpe"]

    # Werte (Prozent außer Sharpe), Differenz und Wertung seit 1.7.0 im Kern (dsh_compare): Max. DD und
    # Volatilität kleiner ist besser; 0 neutral (Differenz 0 auf zwei Stellen oder nicht endlich), 1 besser, 2 schlechter
    def vals(r):
        return [_get(r, "cagr"), _max_r(_get(r, "drawdowns")), _ann_vol(r), _get(r, "statistics")["sharpe"]]
    x_cv = np.ascontiguousarray(np.asarray(np.asarray(vals(x) + vals(compare), dtype=float), dtype=np.float64).ravel())
    cv = np.empty(16)
    _cext.dsh_compare(x_cv, cv)
    rows = []
    for i, m in enumerate(metrics):
        code = cv[12 + i]
        dc = col["neutral"] if code == 0 else (col["positive"] if code == 1 else col["negative"])
        rows.append({"metric": m, "v1": r_sprintf("%.2f", cv[i]), "v2": r_sprintf("%.2f", cv[4 + i]),
                     "diff": r_sprintf("%+.2f", cv[8 + i]), "diff_col": dc})
    return rows


def _rolling_returns(x: Any, rolling_window: float = 1) -> dict | None:
    """Rollierende Renditen über ``rolling_window`` Jahre (kalendergenau annualisiert): ``dict`` mit ``window``
    (Kalendertage), ``values`` und ``idx``; bei zu wenigen Daten ist ``values`` ``None`` (ohne ``idx``)."""
    worth = np.asarray(_get(x, "worth"), dtype=float)
    n_days = worth.size
    dates = _dates_of(x, n_days).astype(np.int64)
    # seit 1.7.0 im Kern (dsh_rolling): Fenster in Kalendertagen, erste Zeile, Zahl der Werte, Werte
    # (bis 1.6.6 fest bis zu 30 Zeilen)
    x_ro = np.concatenate([_dashboard_returns(x)["all_returns"], dates.astype(np.float64)])
    x_ro = np.ascontiguousarray(np.asarray(x_ro, dtype=np.float64).ravel())
    ro = np.empty(int(n_days + 5))
    _cext.dsh_rolling(x_ro, float(n_days), float(rolling_window), ro)
    window = int(ro[0])
    cnt = int(ro[2])
    titel = _roll_title(ro[3], ro[4])
    if cnt == 0:
        return {"window": window, "values": None, "title": titel}
    i0 = int(ro[1])
    return {"window": window, "values": ro[5:5 + cnt], "idx": np.arange(i0 - 1, i0 - 1 + cnt), "title": titel}


def _roll_title(zahl, einheit) -> str:
    """Titel des Felds rollierende Renditen (seit 1.7.0): Zahl und Einheit aus dem Kern (dsh_rolling:
    0 Kalendertage, 1 ganze Monate, 2 ganze Jahre)."""
    return r_sprintf("Rollierende %.0f-%s-Renditen (annualisiert)", float(zahl), ("Tage", "Monats", "Jahres")[int(einheit)])


def _sign_lines(xs, vals) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Linien je Vorzeichen (seit 1.7.0, dsh_sign_lines): x, Werte >= 0, Werte < 0 mit NaN-Lücken, am
    Vorzeichenwechsel ein Punkt auf der Nulllinie in beiden."""
    xs = np.asarray(xs, dtype=float)
    vals = np.asarray(vals, dtype=float)
    n = vals.size
    n_platz = 2 * n - 1 if n else 0
    x_sl = np.ascontiguousarray(np.asarray(np.concatenate([xs, vals]), dtype=np.float64).ravel())
    o = np.empty(int(1 + 3 * n_platz))
    _cext.dsh_sign_lines(x_sl, float(n), o)
    k = int(o[0])
    return o[1:1 + k], o[1 + n_platz:1 + n_platz + k], o[1 + 2 * n_platz:1 + 2 * n_platz + k]


def _monthly_matrix(x: Any) -> tuple[list[str], np.ndarray]:
    """Monatsrenditen in Prozent (Jahre × 12), verkettete einzahlungsbereinigte Tagesrenditen."""
    worth = np.asarray(_get(x, "worth"), dtype=float)
    ds = [str(d) for d in _dates_of(x, worth.size)]
    yy = [int(d[:4]) for d in ds]
    ny = len(set(yy))
    # seit 1.7.0 im Kern (dsh_monthly): Jahre und Matrix (fehlende Monate NA)
    x_mo = np.concatenate([[0.0], _dashboard_returns(x)["all_returns"], yy, [int(d[5:7]) for d in ds]])
    x_mo = np.ascontiguousarray(np.asarray(x_mo, dtype=np.float64).ravel())
    mo = np.empty(int(13 * ny))
    _cext.dsh_monthly(x_mo, float(worth.size), float(ny), mo)
    return [str(int(y)) for y in mo[:ny]], mo[ny:].reshape(ny, 12)


def _correlation(x: Any, compare: Any) -> dict | None:
    """Rollierende Korrelation der bereinigten Tagesrenditen; ``None`` bei zu wenigen Daten."""
    n_days = np.asarray(_get(x, "worth")).size
    rc_x = _dashboard_returns(x)["all_returns"]
    rc_c = _dashboard_returns(compare)["all_returns"]

    def fill_of(r):
        f = _get(r, "filled")
        return np.asarray(f, dtype=bool)[1:] if _len(f) == n_days else np.zeros(max(0, n_days - 1), dtype=bool)
    ok = ~(fill_of(x) | fill_of(compare))
    rx, ry = rc_x[ok], rc_c[ok]
    m = rx.size
    # seit 1.7.0 im Kern (dsh_rolling_cor): Fenster, zeichenbar, Gesamtkorrelation und Werte
    x_co = np.ascontiguousarray(np.asarray(np.concatenate([rx, ry]), dtype=np.float64).ravel())
    co = np.empty(int(m + 3))
    _cext.dsh_rolling_cor(x_co, float(m), co)
    k = int(co[0])
    if co[1] != 1:
        return None
    dts = _dates_of(x, n_days)
    return {"k": k, "rho": co[3:3 + m - k + 1], "dates": dts[1:][ok][k - 1:m], "rho_all": float(co[2])}


# ── Panels (wie julia/src/dsh_dashboard.jl) ─────────────────────────────────────
# Jede Panel-Funktion zeichnet in den Canvas und liefert die dargestellten Werte als
# DataFrame (nicht ausgedünnt, unskaliert wie im Ergebnisobjekt bzw. wie berechnet).

def _frame_of(**cols):
    import pandas as pd
    return pd.DataFrame(cols)


def _no_dates():
    return np.array([], dtype="datetime64[D]")


def _panel_performance(c, cell, x, compare, dash):
    col = c.col
    worth = np.asarray(_get(x, "worth"), dtype=float)
    ext = dash["external_flows"]
    dates = _dates_of(x, worth.size)
    xs = _to_days(dates)
    cw = np.asarray(_get(compare, "worth"), dtype=float) if compare is not None else None
    allv = np.concatenate([worth] + ([cw] if cw is not None else []) + ([dash["invested"]] if ext else []))
    allv = allv[np.isfinite(allv)]
    y_rng = (float(allv.min()), float(allv.max()))
    lo, hi = _r_range(*y_rng)
    p = _Panel(*cell, xs[0], xs[-1], lo, hi)
    ticks = [float(t) for t in r_pretty(*y_rng) if lo <= t <= hi]
    _frame(c, p, title="Wertentwicklung des Depots", ylabel="Depotwert (EUR)", yticks=ticks,
           ylabels=_format_amount(ticks), xticks=_date_ticks(xs[0], xs[-1]))
    dx, dy = _decimate(xs, worth)
    _area(c, p, dx, dy, float(np.min(worth)), _alpha(col["primary"], 0x30))
    _polyline(c, p, dx, dy, color=_col(col["primary"]), width=2.5)
    if ext:
        _polyline(c, p, *_decimate(xs, dash["invested"]), color=_col(col["neutral"]), width=1.5, dash="2,3",
                  step=True)
    legend = []
    if cw is not None:
        _polyline(c, p, *_decimate(xs, cw), color=_col(col["secondary"]), width=2.5, dash="8,5")
        legend = [("Strategie 1", _col(col["primary"]), ""), ("Strategie 2", _col(col["secondary"]), "8,5")]
        if ext:
            legend.append(("Einzahlungen", _col(col["neutral"]), "2,3"))
    elif ext:
        legend = [("Depotwert", _col(col["primary"]), ""), ("Einzahlungen", _col(col["neutral"]), "2,3")]
    if legend:
        _rect(c, p.x0 + 6, p.y0 + 6, 130, 8 + 16 * len(legend), fill="white", stroke=_col(col["grid"]))
        for i, (lab, lc, ld) in enumerate(legend):
            yy = p.y0 + 14 + 16 * i
            _line(c, p.x0 + 12, yy, p.x0 + 36, yy, color=lc, width=2, dash=ld)
            _text(c, p.x0 + 42, yy, lab, size=10)
    _text(c, p.x0 + p.w + 4, _py(p, worth[-1]), _format_amount(worth[-1], signif3=True)[0], size=9,
          color=_col(col["primary"]), weight="bold", bg=_alpha(col["background"], 0xD9))
    cols = {"date": dates, "strategy": worth}
    if cw is not None:
        cols["compare"] = cw
    if ext:
        cols["invested"] = np.asarray(dash["invested"], dtype=float)
    return _frame_of(**cols)


def _panel_drawdown(c, cell, x, dash):
    col = c.col
    ddx = np.asarray(_get(x, "drawdowns"), dtype=float)
    dates = _dates_of(x, ddx.size)
    xs = _to_days(dates)
    dd = ddx * 100
    lo, hi = _r_range(float(np.min(-dd)) * 1.1, 0.0)
    p = _Panel(*cell, xs[0], xs[-1], lo, hi)
    yt, yl = _yaxis(lo, hi)
    _frame(c, p, title="Drawdown-Analyse (zeitgewichtet)" if dash["external_flows"] else "Drawdown-Analyse",
           ylabel="Drawdown (%)", yticks=yt, ylabels=yl, xticks=_date_ticks(xs[0], xs[-1]))
    dx, dy = _decimate(xs, -dd)
    _area(c, p, dx, dy, 0.0, _alpha(col["negative"], 0x40))
    _polyline(c, p, dx, dy, color=_col(col["negative"]), width=2)
    max_dd = _max_r(dd)
    _line(c, p.x0, _py(p, -max_dd), p.x0 + p.w, _py(p, -max_dd), color=_col(col["negative"]), width=1.5, dash="6,4")
    _text(c, p.x0 + 4, _py(p, -max_dd) - 9, r_sprintf("Max.: %.1f%%", max_dd), color=_col(col["negative"]),
          weight="bold", bg=_alpha(col["background"], 0xD9))
    return _frame_of(date=dates, drawdown=ddx)


def _panel_distribution(c, cell, x, dash):
    col = c.col
    if len(dash["returns"]) < 3:
        _empty_panel(c, _Panel(*cell, 0, 1, 0, 1), "Verteilung der Tagesrenditen")
        return _frame_of(**{"return": np.zeros(0)})
    # seit 1.7.0 im Kern (dsh_daily_pct, dsh_distribution): Renditen in Prozent, Klassen wie hist() (rechts
    # geschlossen, seit 1.6.4 mit der Toleranz von hist.default), Mittel, Standardabweichung, Normaldichte über
    # 100 Stützstellen wie seq() mit der Klassenbreite der Balken (bis 1.6.3 (hi - lo) / 50)
    n = len(dash["returns"])
    x_o8 = np.ascontiguousarray(np.asarray(dash["returns"], dtype=np.float64).ravel())
    o8 = np.empty(int(n + 2))
    _cext.dsh_daily_pct(x_o8, float(n), o8)
    rets = o8[:n]
    br = [float(v) for v in r_pretty(float(o8[n]), float(o8[n + 1]), 50, min_n=1)]
    nb = len(br)
    nbe = max(nb, 2)
    x_o9 = np.ascontiguousarray(np.asarray(np.concatenate([rets, br]), dtype=np.float64).ravel())
    o9 = np.empty(int(2 * nbe + 203))
    _cext.dsh_distribution(x_o9, float(n), float(nb), o9)
    br = o9[4:4 + nbe].tolist()
    counts = [int(v) for v in o9[4 + nbe:3 + 2 * nbe]]
    ymax = max(counts) * 1.04
    p = _Panel(*cell, br[0], br[-1], 0.0, ymax)
    yt, yl = _yaxis(0.0, max(counts))
    xt = r_pretty(br[0], br[-1])
    _frame(c, p, title="Verteilung der Tagesrenditen", xlabel="Tagesrendite (%)", ylabel="Häufigkeit",
           yticks=yt, ylabels=yl, xticks=[(float(t), r_format1(float(t))) for t in xt if br[0] <= t <= br[-1]],
           grid=False)
    f = _alpha(col["primary"], 0x80)
    for j, cnt in enumerate(counts):
        if cnt == 0:
            continue
        x0 = _px(p, br[j])
        x1 = _px(p, br[j + 1])
        _svg(c, "<rect x=\"%s\" y=\"%s\" width=\"%s\" height=\"%s\" fill=\"%s\" fill-opacity=\"%s\" stroke=\"%s\" "
                "stroke-width=\"0.6\"/>" % (_c(x0), _c(_py(p, cnt)), _c(x1 - x0), _c(_py(p, 0) - _py(p, cnt)),
                                            _svgcol(f), _svgop(f), _col(col["primary"])))
    mu, sd = float(o9[0]), float(o9[1])
    if o9[2]:
        _polyline(c, p, o9[2 * nbe + 3:2 * nbe + 103].tolist(), o9[2 * nbe + 103:2 * nbe + 203].tolist(),
                  color=_col(col["secondary"]), width=2, dash="6,4")
    _line(c, _px(p, mu), p.y0, _px(p, mu), p.y0 + p.h, color=_col(col["positive"]), width=2, dash="6,4")
    st = _get(x, "statistics")
    lines_ = [r_sprintf("Mittel: %.2f%%", mu), r_sprintf("Std.-Abw.: %.2f%%", sd),
              r_sprintf("Schiefe: %.2f", st["skewness"]), r_sprintf("Wölbung: %.2f", st["kurtosis"])]
    for i, t in enumerate(lines_):
        _text(c, p.x0 + p.w - 6, p.y0 + 12 + 14 * i, t, size=10, color=_col(col["primary"]), anchor="end",
              bg=_alpha(col["background"], 0xD9))
    return _frame_of(**{"return": np.asarray(dash["returns"], dtype=float)})


def _panel_rolling(c, cell, x, dash, rolling_window=1):
    col = c.col
    rr = _rolling_returns(x, rolling_window)
    if rr["values"] is None:
        _empty_panel(c, _Panel(*cell, 0, 1, 0, 1), "Rollierende Renditen (annualisiert)")
        return _frame_of(date=_no_dates(), return_pct=np.zeros(0))
    worth = np.asarray(_get(x, "worth"), dtype=float)
    dates = _dates_of(x, worth.size)
    xs = _to_days(dates)
    rd = xs[rr["idx"]]
    vals = np.asarray(rr["values"], dtype=float)
    ext = dash["external_flows"]
    cagr_pct = (_get(x, "ttwror") if ext else _get(x, "cagr")) * 100
    fin = math.isfinite(cagr_pct)
    fv = np.concatenate([vals, [cagr_pct] if fin else [], [0.0]])
    fv = fv[np.isfinite(fv)]
    lo, hi = _r_range(float(fv.min()), float(fv.max()))
    p = _Panel(*cell, xs[0], xs[-1], lo, hi)
    yt, yl = _yaxis(lo, hi)
    _frame(c, p, title=rr["title"], ylabel="Rendite p. a. (%)",
           yticks=yt, ylabels=yl, xticks=_date_ticks(xs[0], xs[-1]))
    _line(c, p.x0, _py(p, 0), p.x0 + p.w, _py(p, 0), color=_col(col["neutral"]), dash="6,4")
    lx, pos, neg = _sign_lines(rd, vals)
    _polyline(c, p, *_decimate(lx, pos), color=_col(col["positive"]), width=1.5)
    _polyline(c, p, *_decimate(lx, neg), color=_col(col["negative"]), width=1.5)
    if fin:
        _line(c, p.x0, _py(p, cagr_pct), p.x0 + p.w, _py(p, cagr_pct), color=_col(col["primary"]), width=1.5,
              dash="6,4")
        _text(c, p.x0 + 4, _py(p, cagr_pct) - 9, r_sprintf("TTWROR: %.1f%%" if ext else "CAGR: %.1f%%", cagr_pct),
              size=10, color=_col(col["primary"]), weight="bold", bg=_alpha(col["background"], 0xD9))
    return _frame_of(date=dates[rr["idx"]], return_pct=vals)


def _panel_monthly(c, cell, x):
    col = c.col
    years, mat = _monthly_matrix(x)
    ny = len(years)
    p = _Panel(*cell, 0.5, 12.5, 0.5, ny + 0.5)
    _title(c, p, "Monatsrenditen (%)")
    # seit 1.6.4 wie R's image(breaks = seq(-10, 10, length.out = 21)) mit colorRampPalette(c(negative, "white",
    # positive))(20): Klassen rechts geschlossen (.bincode), Farben abgeschnitten
    # (bis 1.6.3 floor-Klassen und gerundete Farben, jede ganze Zahl eine Stufe höher)
    pal = _r_ramp_rgb([_col2rgba(col["negative"]), (1.0, 1.0, 1.0), _col2rgba(col["positive"])], 20)
    hbr = np.arange(-10, 11, dtype=np.float64)

    def heat(v):
        k = int(np.searchsorted(hbr, min(max(v, -10.0), 10.0), side="left")) - 1
        return pal[min(max(k, 0), 19)]
    cw = p.w / 12
    ch = p.h / max(ny, 1)
    ry, rm, rv = [], [], []
    for i in range(ny):
        for j in range(12):
            v = float(mat[i, j])
            if math.isnan(v):
                continue
            ry.append(int(years[i]))
            rm.append(j + 1)
            rv.append(v)
            x0 = p.x0 + j * cw
            y0 = p.y0 + p.h - (i + 1) * ch
            _rect(c, x0, y0, cw, ch, fill=heat(v))
            if ch >= 9:
                _text(c, x0 + cw / 2, y0 + ch / 2, r_sprintf("%.1f", v), size=min(9.0, ch * 0.7), anchor="middle",
                      color="white" if abs(v) > 5 else "black")
    _rect(c, p.x0, p.y0, p.w, p.h, stroke="#CED4DA", sw=0.8)
    for j in range(12):
        _text(c, p.x0 + (j + 0.5) * cw, p.y0 + p.h + 8, _MONATE_KURZ[j], size=9, color="#495057", anchor="end",
              rot=-90)
    step = max(1, -(-ny // 12))
    for i in range(0, ny, step):
        _text(c, p.x0 - 6, p.y0 + p.h - (i + 0.5) * ch, years[i], size=9, color="#495057", anchor="end")
    _text(c, p.x0 + p.w / 2, p.y0 + p.h + 40, "Monat", size=11, color="#495057", anchor="middle")
    _text(c, p.x0 - 44, p.y0 + p.h / 2, "Jahr", size=11, color="#495057", anchor="middle", rot=-90)
    return _frame_of(year=np.asarray(ry, dtype=np.int64), month=np.asarray(rm, dtype=np.int64),
                     return_pct=np.asarray(rv, dtype=float))


def _panel_stats(c, cell, x, compare):
    col = c.col
    p = _Panel(*cell, 0, 1, 0, 1)
    _title(c, p, "Kennzahlen")
    secs = list(_stats_sections(x, compare).items())

    def nl(g):
        return sum(1 + 0.85 * len(ls) + 0.5 for _, ls in g)
    two = nl(secs) > 16
    h = math.ceil(len(secs) / 2)
    groups = [secs[:h], secs[h:]] if two else [secs]
    lh = min(0.88 / max(nl(g) for g in groups), 0.07) * p.h
    for k, g in enumerate(groups):
        x0 = p.x0 + (0.05 + k * 0.46) * p.w
        yy = p.y0 + 0.05 * p.h
        for s, ls in g:
            _text(c, x0, yy + 0.5 * lh, s, size=12, color=_col(col["primary"]), weight="bold")
            yy += lh
            for v in ls:
                _text(c, x0 + 0.03 * p.w, yy + 0.425 * lh, v, size=10.5, color=_col(col["neutral"]))
                yy += 0.85 * lh
            yy += 0.5 * lh
    _rect(c, p.x0 + 0.02 * p.w, p.y0 + 0.02 * p.h, 0.96 * p.w, 0.96 * p.h, stroke=_col(col["grid"]), sw=2)
    sec, lab, val = [], [], []
    for s, ls in secs:
        for v in ls:
            a, _, b = v.partition(": ")
            sec.append(s)
            lab.append(a)
            val.append(b)
    return _frame_of(section=sec, label=lab, value=val)


def _panel_correlation(c, cell, x, compare):
    col = c.col
    r = _correlation(x, compare)
    if r is None:
        _empty_panel(c, _Panel(*cell, 0, 1, 0, 1), "Rollierende Korrelation")
        return _frame_of(date=_no_dates(), correlation=np.zeros(0))
    worth = np.asarray(_get(x, "worth"), dtype=float)
    xs = _to_days(_dates_of(x, worth.size))
    lo, hi = _r_range(-1.0, 1.0)
    p = _Panel(*cell, xs[0], xs[-1], lo, hi)
    yt, yl = _yaxis(-1.0, 1.0)
    _frame(c, p, title="Rollierende Korrelation (%d Tage)" % r["k"], ylabel="Korrelation", yticks=yt, ylabels=yl,
           xticks=_date_ticks(xs[0], xs[-1]))
    _line(c, p.x0, _py(p, 0), p.x0 + p.w, _py(p, 0), color=_col(col["neutral"]), dash="6,4")
    _polyline(c, p, *_decimate(_to_days(r["dates"]), r["rho"]), color=_col(col["primary"]), width=1.5)
    ra = float(r["rho_all"])
    if math.isfinite(ra):
        _line(c, p.x0, _py(p, ra), p.x0 + p.w, _py(p, ra), color=_col(col["secondary"]), width=1.5, dash="6,4")
        _text(c, p.x0 + 4, _py(p, ra) + (9 if ra > 0.8 else -9), r_sprintf("Gesamt: %.2f", ra), size=10,
              color=_col(col["secondary"]), weight="bold", bg=_alpha(col["background"], 0xD9))
    return _frame_of(date=np.asarray(r["dates"]).astype("datetime64[D]"), correlation=np.asarray(r["rho"], dtype=float))


def _panel_comparison(c, cell, x, compare):
    col = c.col
    p = _Panel(*cell, 0, 1, 0, 1)
    _title(c, p, "Strategievergleich")
    rows = _comparison_rows(x, compare, col)

    def X(f):  # noqa: N802
        return p.x0 + f * p.w

    def Y(f):  # noqa: N802
        return p.y0 + (1 - f) * p.h
    _text(c, X(0.35), Y(0.88), "Strategie 1", color=_col(col["primary"]), weight="bold", anchor="end")
    _text(c, X(0.65), Y(0.88), "Strategie 2", color=_col(col["secondary"]), weight="bold", anchor="end")
    _text(c, X(0.95), Y(0.88), "Differenz", color=_col(col["neutral"]), weight="bold", anchor="end")
    for i, r in enumerate(rows):
        yy = 0.70 - (0.70 - 0.16) * i / max(len(rows) - 1, 1)
        _text(c, X(0.05), Y(yy), r["metric"], weight="bold")
        _text(c, X(0.35), Y(yy), r["v1"], color=_col(col["primary"]), anchor="end")
        _text(c, X(0.65), Y(yy), r["v2"], color=_col(col["secondary"]), anchor="end")
        _text(c, X(0.95), Y(yy), r["diff"], color=_col(r["diff_col"]), weight="bold", anchor="end")
    _rect(c, X(0.02), Y(0.98), 0.96 * p.w, 0.96 * p.h, stroke=_col(col["grid"]), sw=2)
    return _frame_of(label=[r["metric"] for r in rows], value=[r["v1"] for r in rows],
                     compare=[r["v2"] for r in rows], diff=[r["diff"] for r in rows])


# ── Zeichnen ────────────────────────────────────────────────────────────────
def plot_dashboard(x, style: Any = ("full", "compact", "custom"), panels: Any = None, compare=None,
                   colors: Any = None, width: float = 1400, height: float | None = None, file: Any = None,
                   rolling_window: float = 1, **kwargs) -> SimLevPlot:
    """``plot.SimLevResult``: mehrteiliges Dashboard als SVG (:class:`simlev._iau_svg.SimLevPlot`).

    ``style``: ``"full"`` (alle Panels), ``"compact"`` (4 Kern-Panels) oder ``"custom"``
    (Panels aus ``panels``; eindeutige Abkürzungen erlaubt). ``compare``: zweites Ergebnis über
    dieselben Tage. ``colors``: ``dict`` mit eigenen Farben (R-Farbname oder Hex-Code; Farbnummer als Text nur
    aus ASCII-Ziffern, z. B. ``"3"``, seit 1.6.4 nicht ``"3.0"``/``"0x1"``),
    nicht genannte aus dem Standard. ``width``, ``height``: Größe in Pixeln, je 300 bis 10000 (3 bis 100 Zoll; Standard 1400 und
    10/14 bzw. 8/12 der Breite). ``file``: zusätzlich als SVG-Datei speichern (nur Endung
    ``.svg``); ohne ``file`` wird nichts geschrieben. ``rolling_window``: Fenster der rollierenden Renditen in
    Jahren (Zahl > 0, Standard 1; seit 1.7.0, bis 1.6.6 fest bis zu 30 Zeilen): ``round(365.25 * rolling_window)``
    Kalendertage, der Wert einer Zeile ist die Rendite seit der letzten Zeile, die so viele Tage oder mehr
    zurückliegt; ist der Zeitraum kürzer, zeigt das Feld „Zu wenige Daten“. Unbekannte Schlüsselwörter sind seit 1.6.4 ein
    Fehler (wie in R; bis 1.6.3 eine Warnung). Auch über ``res.plot(...)`` bzw. ``simlev.plot(res, ...)``.

    ``data`` des Ergebnisses enthält je gezeichnetem Panel (Zeichenreihenfolge) eine Tabelle:
    ``performance`` (``date``, ``strategy``, ggf. ``compare``, ``invested``), ``drawdown``
    (``date``, ``drawdown``), ``distribution`` (``return``), ``rolling`` (``date``,
    ``return_pct``), ``monthly`` (``year``, ``month``, ``return_pct``), ``stats``
    (``section``, ``label``, ``value``), ``correlation`` (``date``, ``correlation``),
    ``comparison`` (``label``, ``value``, ``compare``, ``diff``).
    """
    from ._ipr_pruefen import chk_dots as _chk_dots
    _chk_dots(list(kwargs), (), "plot.SimLevResult")   # seit 1.6.4 (bis 1.6.3 Warnung)
    # seit 1.6.4: x Ergebnis von simulation(), Größe 300 bis 10000 Pixel = 3 bis 100 Zoll
    from ._sim_result import SimLevResult as _SR
    from ._ipr_pruefen import chk_num1, chk_stop as _chk_stop
    if not isinstance(x, _SR):
        _chk_stop("klasse", "plot_dashboard", "x", "simulation()")
    width = chk_num1(width, "plot_dashboard", "width", lo=300, hi=10000)
    height = chk_num1(height, "plot_dashboard", "height", lo=300, hi=10000, null_ok=True)
    rolling_window = chk_num1(rolling_window, "plot.SimLevResult", "rolling_window", lo=0, lo_open=True)   # seit 1.7.0
    if file is not None:
        _check_svg_file(file, "plot_dashboard")
    from ._ipr_pruefen import _match_arg, _pmatch
    try:                                                       # seit 1.6.5: Paketmeldung
        style = _match_arg(style, ("full", "compact", "custom"), "style")
    except ValueError:
        from ._ipr_pruefen import chk_stop as _cs
        _cs("auswahl", "plot.SimLevResult", "style", '"full", "compact", "custom"')
    panels_given = panels is not None
    if panels is None:
        panels = list(_DEFAULT_PANELS)
    pv = [panels] if isinstance(panels, str) else panels
    if not isinstance(pv, (list, tuple, np.ndarray)) or not len(pv) or not all(isinstance(p, str) for p in pv):
        _stop(chk_msg("c.m_plot_simlevresult", ", ".join('"%s"' % p for p in _ALL_PANELS)))
    pm = [_pmatch(p, _ALL_PANELS) for p in pv]
    if any(i is None for i in pm):
        _stop(chk_msg("c.m_plot_simlevresult_2", ", ".join('"%s"' % p for p, i in zip(pv, pm) if i is None), ", ".join('"%s"' % p for p in _ALL_PANELS)))
    panels = list(dict.fromkeys(_ALL_PANELS[i] for i in pm))
    if panels_given and style != "custom":
        _sw.warn(chk_msg("c.m_plot_simlevresult_3", style), stacklevel=2)
    col = _check_colors(colors)

    from ._sim_result import SimLevResult
    xw = _get(x, "worth")
    if compare is not None and (not isinstance(compare, SimLevResult) or _len(_get(compare, "worth")) != _len(xw)):
        if not isinstance(compare, SimLevResult):   # seit 1.6.4 ohne Klasse der Eingabe
            _stop(chk_msg("c.m_plot_dashboard"))
        _stop(chk_msg("m.plot_dashboard", _len(_get(compare, "worth")), _len(xw)))
    if compare is not None:   # seit 1.7.0: auch dieselben Daten (bis 1.6.6 nur die Zahl der Tage)
        _pruef_compare_tage(compare, x)
    skipped: list[str] = []
    if style == "custom" and compare is None and any(p in ("correlation", "comparison") for p in panels):
        skipped = [p for p in panels if p in ("correlation", "comparison")]
        _sw.warn(chk_msg("c.m_alpha_col", ", ".join('"%s"' % p for p in skipped), "benötigen" if len(skipped) > 1 else "benötigt"), stacklevel=2)
        panels = [p for p in panels if p not in skipped]

    if style == "full":
        selected = (["performance", "drawdown", "distribution", "rolling", "monthly", "correlation", "stats",
                     "comparison"] if compare is not None else list(_DEFAULT_PANELS))
        layout = np.arange(1, len(selected) + 1).reshape(-1, 2)
    elif style == "compact":
        selected = ["performance", "drawdown", "distribution", "stats"]
        layout = np.array([[1, 2], [3, 4]])
    else:
        selected = panels
        layout = _dash_custom_layout(len(panels)) if panels else np.array([[1]])

    nr, nc = layout.shape
    W = float(width)
    H = (W * 10 / 14 if nr >= 3 else W * 8 / 12) if height is None else float(height)
    c = _Canvas(col)
    bg = _col2rgba(col["background"])
    _svg_open(c, W, H)
    _rect(c, 0, 0, W, H, fill=_svgcol(bg))
    cw = W / nc
    chh = H / nr

    def cell_of(slot):
        pos = np.argwhere(layout == slot)
        r0, c0 = (int(v) for v in pos.min(axis=0))
        r1, c1 = (int(v) for v in pos.max(axis=0))
        return (c0 * cw + 80, r0 * chh + 40, (c1 - c0 + 1) * cw - 130, (r1 - r0 + 1) * chh - 95)

    data: dict = {}
    if not selected:
        _text(c, W / 2, H / 2 - 8, "Keine zeichenbaren Panels:", size=13, color=_col(col["neutral"]), anchor="middle")
        _text(c, W / 2, H / 2 + 10, "%s ohne Vergleichsergebnis (compare)" % ", ".join(skipped), size=13,
              color=_col(col["neutral"]), anchor="middle")
    else:
        with np.errstate(all="ignore"):
            dash = _dashboard_returns(x)
            order = [p for p in _ALL_PANELS if p in selected]
            for slot, pn in enumerate(order, start=1):
                cell = cell_of(slot)
                if pn == "performance":
                    data[pn] = _panel_performance(c, cell, x, compare, dash)
                elif pn == "drawdown":
                    data[pn] = _panel_drawdown(c, cell, x, dash)
                elif pn == "distribution":
                    data[pn] = _panel_distribution(c, cell, x, dash)
                elif pn == "rolling":
                    data[pn] = _panel_rolling(c, cell, x, dash, rolling_window)
                elif pn == "monthly":
                    data[pn] = _panel_monthly(c, cell, x)
                elif pn == "stats":
                    data[pn] = _panel_stats(c, cell, x, compare)
                elif pn == "correlation":       # nur mit compare ausgewählt (oben)
                    data[pn] = _panel_correlation(c, cell, x, compare)
                elif pn == "comparison":
                    data[pn] = _panel_comparison(c, cell, x, compare)
    d = SimLevPlot(_svg_close(c), data, x, "SimLevResult")
    if file is not None:
        _write_svg(file, d, "plot_dashboard")
    return d


def export_dashboard(x, filename: str = "dashboard.svg", width: float = 14, height: float = 10, **kwargs):
    """Dashboard als SVG-Datei speichern (Größe in Zoll wie in R, 100 px je Zoll).

    Weitere Argumente gehen an :func:`plot_dashboard` (unbekannte → Warnung). Es gibt nur SVG:
    Eine andere Dateiendung bricht vor dem Zeichnen mit einer Meldung ab. Meldung wie in R nach
    ``stderr``.
    """
    # seit 1.6.4: Prüfung vor dem Zeichnen; kwargs nur Argumente von plot.SimLevResult
    from ._sim_result import SimLevResult as _SR
    from ._ipr_pruefen import chk_dots, chk_name1, chk_num1, chk_stop as _chk_stop
    fn = "export_dashboard"
    if not isinstance(x, _SR):
        _chk_stop("klasse", fn, "x", "simulation()")
    filename = chk_name1(filename, fn, "filename")
    width = chk_num1(width, fn, "width", lo=3, hi=100)
    height = chk_num1(height, fn, "height", lo=3, hi=100)
    chk_dots(list(kwargs), ("style", "panels", "compare", "colors", "rolling_window"), fn)
    import os as _os                                           # seit 1.6.5: Ordner vorab prüfen
    dn = _os.path.dirname(filename)
    if not _os.path.isdir(dn if dn else "."):
        _chk_stop("c.dash_ordner", fn, dn if dn else ".")
    _check_svg_file(filename, "export_dashboard")
    d = plot_dashboard(x, width=width * 100, height=height * 100, **kwargs)
    _write_svg(filename, d, "export_dashboard")
    sys.stderr.write("export_dashboard: Dashboard gespeichert in %s\n" % filename)
    return None


# plot.SimLevResult: Dashboard als SVG (wie Julias `_plot_method(plot_dashboard, "SimLevResult")`); die Methode
# registriert dieses Modul an der Klasse der Engine
from ._sim_result import SimLevResult  # noqa: E402
from ._iau_svg import _plot_method  # noqa: E402

SimLevResult.plot = _plot_method(plot_dashboard, "SimLevResult", strict=True)   # unbekannte Argumente: Fehler

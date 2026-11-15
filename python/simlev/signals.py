"""Parametrisierbare Signal-Bausteine (Gegenstück zu ``r/R/signals.R``).

Jeder Baustein nimmt eine Kursreihe und liefert ``{"buy": ..., "sell": ...}``
mit logischen Vektoren gleicher Länge (NA -> False). Das ist das Format, das
``bootstrap_study()`` und ``param_search()`` über ``signal = function(df)``
erwarten. Fenster zählen in Zeilen.

Semantik in :func:`simulation`: Kauf nur, wenn das Asset nicht gehalten wird
und ``buy`` wahr ist; Verkauf, wenn es gehalten wird und ``sell`` wahr ist.
Sind beide falsch (Band/Hysterese), bleibt der Zustand unverändert.
"""
from __future__ import annotations

import math
from collections.abc import Mapping

import numpy as np

from . import _ext
from ._r import libm as _libm
from ._r.fmt import NA_REAL
from ._r import stats as _st
from ._r.rnum import r_mean
from ._signals_core import roll_cov_core, roll_mean_core
from ._r.base import quiet_fp
from .data_prep import _as_numeric, _match_arg
from ._pruefen import chk_int1, chk_msg, chk_num1, chk_scalar, chk_stop

_IMAX = 2147483647


def _isna1(v) -> bool:
    import pandas as pd
    return v is None or v is pd.NA or (isinstance(v, (float, np.floating)) and math.isnan(v))


def _sig_x(x, fn):
    """Kursreihe prüfen (seit 1.6.4; R: .sig_x): numerischer Vektor (keine Matrix, keine
    Tabelle, kein Text, keine Kategorie, keine Wahrheitswerte; leer erlaubt; nur NA zählt als Zahlenvektor)."""
    import pandas as pd
    bad = isinstance(x, (pd.DataFrame, Mapping, str, bytes)) or (isinstance(x, np.ndarray) and x.ndim > 1)
    if not bad:
        if isinstance(x, pd.Series):
            if isinstance(x.dtype, pd.CategoricalDtype):
                chk_stop("faktor", fn, "x")
            elif x.dtype.kind in "fiu":
                return
            vals = [] if bad else list(x.to_numpy(dtype=object))
        elif isinstance(x, np.ndarray):
            if x.dtype.kind in "fiu":
                return
            vals = list(x.ravel())
        elif isinstance(x, (list, tuple)):
            vals = list(x)
        else:
            vals = [x]
        bad = bad or not all(_isna1(v) or (isinstance(v, (int, float, np.integer, np.floating))
                                           and not isinstance(v, (bool, np.bool_))) for v in vals)
    if bad:
        chk_stop("zahlen", fn, "x")


def _sig_win(x, fn, arg, lo=1, null_ok=False):
    """Fenster bzw. Verzögerung: einzelne endliche Zahl >= lo bis zur R-Ganzzahlgrenze; seit 1.6.4 ganze Zahl
    (bis dahin abgeschnitten)."""
    x = chk_num1(x, fn, arg, lo=lo, hi=_IMAX, null_ok=null_ok)
    return chk_int1(x, fn, arg, lo=lo, null_ok=null_ok)

__all__ = ["signal_sma", "signal_ema", "signal_crossover", "signal_momentum", "signal_drawdown",
           "signal_volatility", "signal_combine", "signal_threshold", "signal_cross"]

_NAN = NA_REAL   # R-NA_real_
_NAN_PLAIN = float("nan")   # nicht gesetzter Platz im Parameterfeld des Indikatorkerns


def _roll_mean(x, n):
    """Rollierender Mittelwert (Fenster ``n`` inkl. aktueller Zeile; NA für Fenster mit fehlendem Wert)."""
    return roll_mean_core(_as_numeric(x), int(n))


def _roll_var(x, n):
    """Rollierende Varianz (Populationsform, Zwei-Pass)."""
    x = _as_numeric(x)
    with np.errstate(invalid="ignore", over="ignore"):
        return roll_cov_core(x, x, int(n))


def _roll_cov(x, y, n):
    """Rollierende Kovarianz (Populationsform, Zwei-Pass)."""
    with np.errstate(invalid="ignore", over="ignore"):
        return roll_cov_core(_as_numeric(x), _as_numeric(y), int(n))


def _rfilter_recursive1(x, f, init):
    """``stats::filter(x, f, method = "recursive", init = init)`` mit einem Koeffizienten."""
    return np.asarray(_st.filter(x, f, method="recursive", init=init), dtype=np.float64).ravel()


def _sig_ema_na(x, fn):
    """Hinweis bei fehlenden Kursen für den exponentiellen Durchschnitt (seit 1.6.5)."""
    i = np.flatnonzero(np.isnan(np.asarray(x, dtype=np.float64)))
    if i.size:
        import warnings
        warnings.warn(chk_msg("b2.ema_na", fn, int(i[0]) + 1), UserWarning, stacklevel=3)


def _sig_kern_ma(x, n, ema):
    """Einfacher bzw. exponentieller Durchschnitt über den Indikatorkern (``indicator_ma``, sma bzw. ema mit Start als
    SMA; seit 1.6.6, R ``.sig_kern_ma``)."""
    from . import indicators as _ind
    par = [float(n), _NAN_PLAIN, 1.0 if ema else _NAN_PLAIN, _NAN_PLAIN, _NAN_PLAIN, _NAN_PLAIN, _NAN_PLAIN]
    out, _ = _ind._run(5, 4 if ema else 1, np.ascontiguousarray(x, dtype=np.float64), None, None, par, 1)
    return np.array(out[:, 0])


def _sig_sma(x, n):
    """SMA der Signale (seit 1.6.6 über den Indikatorkern; dieselben Bits wie ``_roll_mean``; R ``.sig_sma``)."""
    return _sig_kern_ma(_as_numeric(x), n, False)


def _sig_ema(x, n):
    """EMA der Signale (seit 1.6.6 über den Indikatorkern von der ersten vorhandenen Zeile bis vor den nächsten
    fehlenden Wert, danach NA; mit unendlichen Kursen wie bisher ``_ema``; dieselben Bits; R ``.sig_ema``)."""
    x = np.asarray(_as_numeric(x), dtype=np.float64)
    if np.isinf(x).any():
        return _ema(x, n)
    m = len(x)
    out = np.full(m, _NAN)
    nn = np.flatnonzero(~np.isnan(x))
    if not nn.size:
        return out
    f = int(nn[0])
    g = np.flatnonzero(np.isnan(x[f:]))
    e = m if not g.size else f + int(g[0])
    out[f:e] = _sig_kern_ma(x[f:e], n, True)
    return out


def _ema(x, n):
    """Exponentieller gleitender Durchschnitt (Start mit dem einfachen Mittel der ersten ``n`` Werte; seit 1.6.5
    nach führenden NA)."""
    x = np.asarray(x, dtype=np.float64)
    nn = np.flatnonzero(~np.isnan(x))
    if nn.size and nn[0] > 0:
        out = np.full(len(x), _NAN)
        out[nn[0]:] = _ema(x[nn[0]:], n)
        return out
    n = int(n)
    m = len(x)
    out = np.full(m, _NAN)
    if n < 1 or n > m:
        return out
    a = 2 / (n + 1)
    out[n - 1] = r_mean(x[:n])
    if n < m:
        out[n:] = _rfilter_recursive1(a * x[n:], 1 - a, out[n - 1])
    return out


def _cmp(op, a, b):
    a = np.asarray(a, dtype=np.float64)
    b = np.asarray(b, dtype=np.float64)
    with np.errstate(invalid="ignore"):
        res = op(a, b)
    na = np.isnan(a) | np.isnan(b)
    return res & ~na


def _sig_clean(v):
    """Logischer Vektor ohne NA (NA, NaN und ``None`` → ``False``); Schnellweg für bool- und float64-Felder (seit
    1.6.1, gleiche Werte wie die Schleife: ``bool(x)`` ist dort ``x != 0``)."""
    a = np.asarray(v)
    if a.dtype == np.bool_:
        return a.ravel().astype(bool)
    if a.dtype == np.float64:
        a = a.ravel()
        return ~np.isnan(a) & (a != 0)
    return np.array([bool(x) if x is not None and not (isinstance(x, float) and math.isnan(x)) else False
                     for x in np.asarray(v, dtype=object).ravel()], dtype=bool)


def _sig_out(buy, sell, lag=0):
    """Signale um ``lag`` Zeilen verzögern und NA bereinigen."""
    lag = int(lag)
    buy = _sig_clean(buy)
    sell = _sig_clean(sell)
    if lag > 0:
        m = len(buy)
        lag = min(lag, m)   # seit 1.6.4: lag >= Länge ergibt nur False (bis 1.6.3 falsche Länge)
        buy = np.concatenate([np.zeros(lag, dtype=bool), buy[: m - lag]])
        sell = np.concatenate([np.zeros(lag, dtype=bool), sell[: m - lag]])
    return {"buy": buy, "sell": sell}


def _sig_in_head(fn, x, data, column):
    """Eingabe der Signale (seit 1.6.6; R ``.sig_in_head``): Vektor ``x`` oder Tabelle ``data`` mit
    Spalte ``column``; seit 1.6.6 auch die Tabelle als erstes Argument (wie ``indicator_*``). Rückgabe (Kurse als
    float64, Tabelle ja/nein, Tabelle)."""
    import pandas as pd
    if isinstance(x, pd.DataFrame):
        if data is not None:
            chk_stop("i1a.x_data", fn)
        data, x = x, None
    if data is None:
        if x is None:
            chk_stop("fehlt", fn, "x")
        _sig_x(x, fn)
        if column is not None:
            chk_stop("m2.column_vektor", fn)
        return _as_numeric(x), False, None
    from ._pruefen import chk_cols, chk_df, chk_name1
    from .data_prep import _e5_numcols
    if x is not None:
        chk_stop("i1a.x_data", fn)
    chk_df(data, fn, "data")
    if column is None:
        chk_stop("m2.column", fn)
    chk_name1(column, fn, "column")
    chk_cols(data, ["date", column], fn)
    _e5_numcols(data, [column], fn)
    return _as_numeric(data[column]), True, data


def _sig_in_mask(fn, xv, tab, trading, data, column, mit_muster=False):
    """Maske je Zeile (``None`` = alle Zeilen) und ppy der Handelstage (NaN ohne Datum); Hinweis bei Vektoren ohne Maske,
    die nach Kalendertagsdaten aussehen (R ``.sig_in_mask``)."""
    from . import indicators as _ind
    from ._util import _message
    xv = np.ascontiguousarray(xv, dtype=np.float64)
    if tab:
        from .data_prep import _days, _e5_data_dates
        if trading is not None:
            chk_stop("i1a.trading_tabelle", fn)
        day = _days(_e5_data_dates(data, fn, fn + ": data$date")) if len(data) else np.empty(0)
        mask, cn, ppy = _ind._mask(xv, _ind._filled(data, column, day), day, _ind._MASK["auto"])
        # seit 1.6.6 Hinweis bei auffällig vielen Werktagen mit unverändertem Kurs (ruhige Reihe; Ergebnis unverändert)
        k = cn[2]
        nw = int(np.count_nonzero(np.isin(np.mod(np.floor(day) + 4, 7), (1, 2, 3, 4, 5))))
        if k > 0 and 20 * k > nw:
            _message(chk_msg("bs.hinweis_ruhig", fn, column, k, nw))
        return (mask != 0, ppy, None) if mit_muster else (mask != 0, ppy)
    if trading is not None:
        t = _ind._logical(trading, xv.size)
        if t is None:
            chk_stop("i1a.trading", fn)
        return (t, _NAN, None) if mit_muster else (t, _NAN)
    _, cn, _ = _ind._mask(xv, None, None, _ind._MASK["vektor"])
    w = cn[4]
    mu = w >= 4 and 5 * cn[3] >= 4 * w
    if mu:
        _message(chk_msg("i1a.hinweis_muster", fn, cn[3], w))
    # muster: Wochenendmuster erkannt (True), sicher keins (False, ab 4 Wochen), sonst None
    return (None, _NAN, (mu if w >= 4 else None)) if mit_muster else (None, _NAN)


def _sig_run(xv, mask, lag, f):
    """Bedingungen ``f(x) -> (buy, sell)`` auf den Handelstagen, ``lag`` in Handelstagen, dann auf alle Zeilen
    fortgeschrieben (vor dem ersten Handelstag False; R ``.sig_run``)."""
    if mask is None or bool(np.all(mask)):
        b, s = f(xv)
        return _sig_out(b, s, lag)
    m = np.asarray(mask, dtype=bool)
    b, s = f(xv[m])
    o = _sig_out(b, s, lag)
    k = np.cumsum(m)
    sel = k > 0

    def ex(v):
        r = np.zeros(k.size, dtype=bool)
        r[sel] = np.asarray(v, dtype=bool)[k[sel] - 1]
        return r
    return {"buy": ex(o["buy"]), "sell": ex(o["sell"])}


def signal_sma(x=None, *, n=200, band=0, lag=0, trading=None, data=None, column=None):
    """Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        n: Fensterlänge in Zeilen (Standard: 200 bei ``signal_sma`` und ``signal_ema``, 250 bei
            ``signal_momentum``, 20 bei ``signal_volatility``).
        band: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
            ``signal_momentum`` und ``signal_volatility`` in Prozentpunkten um ``threshold``.
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 1000
        d = pd.DataFrame({"date": pd.date_range("2018-01-01", periods=n)})
        d["A"] = 100 * np.cumprod(1 + rng.normal(2e-4, 0.01, n))
        s = simlev.signal_sma(d["A"], n=200, band=1, lag=1)
        d["buy"], d["sell"] = s["buy"], s["sell"]
        res = simlev.simulation(d, simlev.create_strategy(A=simlev.asset_config(asset_class="etf", trading="signal",
                                                                                 signal_buy="buy", signal_sell="sell")))
        print(res["buys"], res["sells"])
    """
    fn = "signal_sma"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)

    def f(xv):
        s = _sig_sma(xv, n)
        return _cmp(np.greater_equal, xv, s * (1 + band / 100)), _cmp(np.less, xv, s * (1 - band / 100))
    return _sig_run(xv, mask, lag, f)


def signal_ema(x=None, *, n=200, band=0, lag=0, trading=None, data=None, column=None):
    """Wie :func:`signal_sma` mit exponentiellem Durchschnitt (Glättung 2/(n+1)).

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        n: Fensterlänge in Zeilen (Standard: 200 bei ``signal_sma`` und ``signal_ema``, 250 bei
            ``signal_momentum``, 20 bei ``signal_volatility``).
        band: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
            ``signal_momentum`` und ``signal_volatility`` in Prozentpunkten um ``threshold``.
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        print(simlev.signal_ema(x, n=200, band=1)["buy"].sum())
    """
    fn = "signal_ema"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    _sig_ema_na(xv if mask is None else xv[np.asarray(mask, dtype=bool)], fn)

    def f(xv):
        s = _sig_ema(xv, n)
        return _cmp(np.greater_equal, xv, s * (1 + band / 100)), _cmp(np.less, xv, s * (1 - band / 100))
    return _sig_run(xv, mask, lag, f)


def signal_crossover(x=None, *, fast=50, slow=200, type=("sma", "ema"), band=0, lag=0, trading=None,  # noqa: A002
                     data=None, column=None):
    """Schneller über langsamem Durchschnitt.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        fast, slow: Fensterlängen in Zeilen für den schnellen und den langsamen Durchschnitt (Standard 50 und 200;
            ``fast < slow``).
        type: Art der Durchschnitte bei ``signal_crossover``: ``"sma"`` (Standard) oder ``"ema"``.
        band: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
            ``signal_momentum`` und ``signal_volatility`` in Prozentpunkten um ``threshold``.
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        print(simlev.signal_crossover(x, fast=50, slow=200)["buy"].sum())
    """
    fn = "signal_crossover"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    fast = _sig_win(fast, fn, "fast")
    slow = _sig_win(slow, fn, "slow")
    type_ = _match_arg(chk_scalar(type), ("sma", "ema"))
    if fast >= slow:
        chk_stop("b2b.m_signal_crossover")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    if type_ == "ema":
        _sig_ema_na(xv if mask is None else xv[np.asarray(mask, dtype=bool)], fn)

    def g(xv):
        f = _sig_sma(xv, fast) if type_ == "sma" else _sig_ema(xv, fast)
        s = _sig_sma(xv, slow) if type_ == "sma" else _sig_ema(xv, slow)
        return _cmp(np.greater_equal, f, s * (1 + band / 100)), _cmp(np.less, f, s * (1 - band / 100))
    return _sig_run(xv, mask, lag, g)


def signal_momentum(x=None, *, n=250, threshold=0, band=0, lag=0, trading=None, data=None, column=None):
    """Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter ``threshold - band``.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        n: Fensterlänge in Zeilen (Standard: 200 bei ``signal_sma`` und ``signal_ema``, 250 bei
            ``signal_momentum``, 20 bei ``signal_volatility``).
        threshold: Schwelle in Prozent: bei ``signal_momentum`` für die Rendite über ``n`` Zeilen (Standard 0),
            bei ``signal_volatility`` für die Volatilität in Prozent p. a. (Standard 25).
        band: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
            ``signal_momentum`` und ``signal_volatility`` in Prozentpunkten um ``threshold``.
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        print(simlev.signal_momentum(x, n=250)["buy"].sum())
    """
    fn = "signal_momentum"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n")
    threshold = chk_num1(threshold, fn, "threshold")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)

    def f(x):
        m = len(x)
        r = np.full(m, _NAN)
        if int(n) < m:
            with np.errstate(invalid="ignore", divide="ignore"):
                r[int(n):] = 100 * (x[int(n):] / x[: m - int(n)] - 1)
        return _cmp(np.greater_equal, r, threshold + band), _cmp(np.less, r, threshold - band)
    return _sig_run(xv, mask, lag, f)


def signal_drawdown(x=None, *, sell_dd=20, buy_dd=10, window=None, lag=0, trading=None, data=None, column=None):
    """Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf unter ``buy_dd`` Prozent.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        sell_dd, buy_dd: Abstand zum Hoch in Prozent (positiv, 20 = 20 % unter dem Hoch); ``buy_dd`` darf nicht
            größer als ``sell_dd`` sein (Standard 20 und 10).
        window: Fenster in Zeilen für das rollierende Hoch (Standard ``None`` = laufendes Hoch seit Beginn).
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        print(simlev.signal_drawdown(x, sell_dd=20, buy_dd=10)["sell"].sum())
    """
    fn = "signal_drawdown"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    sell_dd = chk_num1(sell_dd, fn, "sell_dd", lo=0, lo_open=True, hi=100)
    buy_dd = chk_num1(buy_dd, fn, "buy_dd", lo=0, lo_open=True, hi=100)
    window = _sig_win(window, fn, "window", null_ok=True)
    lag = _sig_win(lag, fn, "lag", lo=0)
    if buy_dd > sell_dd:
        chk_stop("b2b.m_signal_drawdown")
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_run(xv, mask, lag, lambda x: _sig_dd(x, sell_dd, buy_dd, window))


def _sig_dd(x, sell_dd, buy_dd, window):
    """Rechnung von ``signal_drawdown`` (Bedingungen buy, sell) auf einem Vektor (R ``.sig_dd``)."""
    xp = np.where(np.isnan(x), -math.inf, x)
    if window is None:
        peak = np.maximum.accumulate(xp) if len(xp) else xp
    else:
        w = int(window)
        m = len(x)
        if w >= 1:   # gleitendes Maximum im Kern (seit 1.6.3, O(m)); gleiche Werte gewinnt das erste (wie R max())
            peak = np.empty(m)
            _ext.roll_max_core(np.ascontiguousarray(xp, dtype=np.float64), min(w, max(m, 1)), 0, peak)
        else:        # w < 1: Fehler aus np.max wie bisher (R: Fehler bzw. NA)
            peak = np.array([np.max(xp[max(0, i - w + 1): i + 1]) for i in range(m)], dtype=np.float64)
    with np.errstate(invalid="ignore", divide="ignore"):
        dd = 100 * (1 - x / peak)
    return _cmp(np.less, dd, buy_dd), _cmp(np.greater_equal, dd, sell_dd)


def signal_volatility(x=None, *, n=20, threshold=25, band=0, ppy=None, lag=0, trading=None, data=None, column=None):
    """Realisierte Volatilität der Log-Renditen über ``n`` Zeilen in Prozent p. a.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        x: Numerischer Vektor mit Kursniveaus (z. B. ``df["eu"]``); seit 1.6.6 auch die Tabelle (wie ``data``,
            Spalte über ``column``; wie bei ``indicator_*``).
            Seit 1.6.6: ``trading`` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA,
            ein Wert je Zeile (z. B. ``series_trading_days(data, "spx")``); oder statt ``x`` eine Tabelle ``data`` mit
            Kursspalte ``column`` (Handelstage wie bei den Indikatoren: Attribut ``filled`` aus ``series_align()``,
            ohne ``filled`` bei Kalendertagsdaten mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage).
            Dann zählen Fenster, ``lag`` und Renditen in Handelstagen, an den übrigen Zeilen gilt das Signal des
            vorigen Handelstags (davor falsch). Ohne beides zählt jede Zeile (bei einem Vektor, der nach
            Kalendertagsdaten aussieht, mit Hinweis).
        n: Fensterlänge in Zeilen (Standard: 200 bei ``signal_sma`` und ``signal_ema``, 250 bei
            ``signal_momentum``, 20 bei ``signal_volatility``).
        threshold: Schwelle in Prozent: bei ``signal_momentum`` für die Rendite über ``n`` Zeilen (Standard 0),
            bei ``signal_volatility`` für die Volatilität in Prozent p. a. (Standard 25).
        band: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
            ``signal_momentum`` und ``signal_volatility`` in Prozentpunkten um ``threshold``.
        ppy: Zeilen je Jahr für die Annualisierung der Volatilität (Standard 365.25 für Kalendertagsdaten; bei
            Handelstagsdaten z. B. 252). Wird nicht aus den Daten ermittelt.
            Seit 1.6.6 Standard ``None``: bei einem Vektor ohne ``trading`` 365.25 (wie bisher),
            mit ``data`` die Handelstage je Jahr aus den Daten, bei einem Vektor mit ``trading`` Pflicht. Zeigt ein
            Vektor ohne ``trading`` und ``ppy`` ab 4 Wochen kein Wochenendmuster (eher Handelstagsdaten), kommt ein
            Hinweis; das Ergebnis bleibt gleich.
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        print(simlev.signal_volatility(x, n=20, threshold=25)["buy"].sum())
    """
    fn = "signal_volatility"
    x, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n", lo=2)                 # seit 1.6.5: n >= 2, Kurse > 0
    threshold = chk_num1(threshold, fn, "threshold", lo=0)
    band = chk_num1(band, fn, "band", lo=0)
    ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True, null_ok=True)
    lag = _sig_win(lag, fn, "lag", lo=0)
    with np.errstate(invalid="ignore"):
        if (x <= 0).any():
            chk_stop("b2.kurs_positiv", fn)
    mask, ppy_t, muster = _sig_in_mask(fn, x, tab, trading, data, column, mit_muster=True)
    # ppy seit 1.6.6: None = 365.25 bei einem Vektor ohne trading, bei einer Tabelle aus den
    # Handelstagen; Vektor mit trading: Pflicht
    if ppy is None:
        if tab:
            if len(x) and not math.isfinite(ppy_t):
                chk_stop("i1a.ppy_unbestimmt", fn, column)
            ppy = ppy_t
        elif trading is not None:
            chk_stop("i1a.ppy_fehlt", fn)
        else:
            ppy = 365.25
            # seit 1.6.6: Hinweis, wenn der Vektor kein Wochenendmuster zeigt (eher Handelstagsdaten; Ergebnis unverändert)
            if muster is False:
                from ._util import _message
                _message(chk_msg("bs.hinweis_ppy", fn))

    def f(x):
        r = np.concatenate([[_NAN], np.diff(_libm.log(x))]) if len(x) else np.empty(0)
        r0 = r.copy()
        r0[np.isnan(r0)] = 0
        rv = _roll_var(r0, n)
        with np.errstate(invalid="ignore"):
            pm = np.where(np.isnan(rv), _NAN, np.maximum(rv, 0))
            v = 100 * np.sqrt(pm * n / max(n - 1, 1) * ppy)
        v[: min(int(n), len(v))] = _NAN
        return _cmp(np.less_equal, v, threshold - band), _cmp(np.greater, v, threshold + band)
    return _sig_run(x, mask, lag, f)


def _get(z, k):
    if isinstance(z, Mapping):
        return z.get(k)
    return getattr(z, k, None)


def signal_combine(*signals, op=("and", "or")):
    """Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

    Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das ``bootstrap_study()`` und
    ``param_search()`` für ``signal = function(df) ...`` erwarten: Die Elemente ``buy`` und ``sell`` werden dort
    als gleichnamige Spalten an den Datensatz angehängt. Für ``simulation()`` hängt man sie selbst an und nennt
    sie in ``asset_config()`` (``trading = "signal"``, ``signal_buy``, ``signal_sell``); für ``tactical_rules()``
    lassen sie sich direkt als Bedingung verwenden.

    Args:
        *signals: Bei ``signal_combine``: Signal-Listen ``{"buy": ..., "sell": ...}`` gleicher Länge (sonst
            Fehler).
        op: Verknüpfung bei ``signal_combine``: ``"and"`` (Standard) oder ``"or"``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).

    Details:
        Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus
        ``series_align()``, oder eine Tabelle (``data`` mit ``column``). Alle Fenster (``n``, ``fast``, ``slow``,
        ``window``, ``lag``) zählen Handelstage: bei einer Tabelle wie bei den Indikatoren (siehe ``data``), bei
        einem Vektor alle Zeilen bzw. die Handelstage aus ``trading``. Solange ein Fenster noch nicht gefüllt ist,
        sind beide Signale ``False`` (außer bei
        ``signal_drawdown``, das anfangs das Hoch der bisherigen Zeilen verwendet). ``x`` sollte keine NA
        enthalten: Bei Durchschnitten liefern Fenster mit NA kein Signal, beim exponentiellen Durchschnitt auch
        alle folgenden Zeilen; bei ``signal_drawdown`` nur die Zeile mit NA (das Hoch wird ohne sie fortgeführt).

        Eingaben (seit 1.6.4 geprüft): ``x`` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
        Kategorie, keine Wahrheitswerte; leer erlaubt); ``n``, ``fast``, ``slow``, ``window`` je eine endliche Zahl
        ``>= 1``, ``lag >= 0`` (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; ``lag`` ab der Länge von ``x`` ergibt nur
        ``False``); ``band >= 0``; ``sell_dd``, ``buy_dd`` größer 0 und höchstens 100; bei ``signal_volatility``
        ``threshold >= 0`` und ``ppy > 0``; bei ``signal_combine`` ``buy`` und ``sell`` je True/False oder 0/1
        (NA bleibt NA: Ergebnis dann als object-Feld mit ``None``).

        ``band`` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale ``False``, der
        Zustand in ``simulation()`` bzw. ``signal_state()`` bleibt dann unverändert. Bei Durchschnitten
        (``signal_sma``, ``signal_ema``, ``signal_crossover``) ist ``band`` relativ zum Durchschnitt in Prozent,
        bei ``signal_momentum`` und ``signal_volatility`` ein Abstand in Prozentpunkten zu ``threshold``.

        - signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten ``n`` Zeilen
          (einschließlich der aktuellen): Kauf ab ``SMA * (1 + band/100)``, Verkauf unter ``SMA * (1 -
          band/100)``, dazwischen bleibt der Zustand.
        - signal_ema: Wie ``signal_sma`` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem
          einfachen Mittel der ersten ``n`` Werte).
        - signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das ``(1 +
          band/100)``-fache des langsamen erreicht, Verkauf unter dem ``(1 - band/100)``-fachen.
        - signal_momentum: Rendite über ``n`` Zeilen in Prozent: Kauf ab ``threshold + band``, Verkauf unter
          ``threshold - band``.
        - signal_drawdown: Verkauf ab ``sell_dd`` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg),
          solange der Abstand unter ``buy_dd`` Prozent liegt; dazwischen bleibt der Zustand.
        - signal_volatility: Realisierte Volatilität der Log-Renditen über ``n`` Zeilen, annualisiert mit ``ppy``,
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``.
        - signal_combine: Verknüpft Signale: ``"and"`` kauft nur, wenn alle kaufen, und verkauft, sobald eines
          verkauft; ``"or"`` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

        Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
        Indikatorpaketen (TTR z. B. ``ROC`` mit ``n = 1``, ``volatility`` mit ``n = 10``): 200 bei ``signal_sma`` und
        ``signal_ema`` und 50/200 bei ``signal_crossover`` (die verbreitete 200-Tage-Linie), 250 bei ``signal_momentum``
        (rund zwölf Monate Börsentage), ``sell_dd = 20`` bei ``signal_drawdown`` (20 % unter dem Hoch gilt verbreitet
        als Grenze einer Baisse) mit Wiedereinstieg ab ``buy_dd = 10`` (eigene Wahl), ``n = 20`` bei
        ``signal_volatility`` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(2e-4, 0.01, 1000))
        both = simlev.signal_combine(simlev.signal_sma(x, n=200), simlev.signal_volatility(x, n=20, threshold=25))
        print(both["buy"].sum())
    """
    op = _match_arg(chk_scalar(op), ("and", "or"))
    s = list(signals)
    if not s:
        chk_stop("b2b.m_signal_combine")
    # seit 1.6.4: je Signal buy und sell, jeweils True/False oder 0/1 (NA erlaubt, bleibt NA
    # wie in R; bis 1.6.3 las Python NaN und Text als True)
    vb, vs = [], []
    for i, z in enumerate(s, start=1):
        # seit 1.6.5 (Nebenpunkt): eine Tabelle (DataFrame) ist kein Signal (wie R)
        tab = type(z).__name__ == "DataFrame" and type(z).__module__.startswith("pandas")
        b = _sig_vals(_get(z, "buy")) if not tab and (isinstance(z, Mapping) or hasattr(z, "buy")) else None
        c = _sig_vals(_get(z, "sell")) if not tab and (isinstance(z, Mapping) or hasattr(z, "sell")) else None
        if b is None or c is None:
            chk_stop("e1.signal", "signal_combine", i)
        vb.append(b)
        vs.append(c)
    lens = [b[0].size for b in vb]
    slen = [c[0].size for c in vs]
    if any(L != lens[0] for L in lens) or any(a != b for a, b in zip(slen, lens)):
        raise ValueError(chk_msg("b2b.m_sig_ok", ", ".join(str(L) for L in lens)))   # seit 1.6.6 aus der Tabelle
    if any(bool(m.any()) for _, m in vb + vs):   # mit NA: dreiwertig wie R (&, |, all, any)
        return {"buy": _sig_comb(vb, op == "and"), "sell": _sig_comb(vs, op != "and")}
    B = np.column_stack([v for v, _ in vb])
    S = np.column_stack([v for v, _ in vs])
    if op == "and":
        return {"buy": B.all(axis=1), "sell": S.any(axis=1)}
    return {"buy": B.any(axis=1), "sell": S.all(axis=1)}


def _sig_vals(v):
    """Signalvektor als Paar (Werte, NA-Maske) aus bool-Feldern; ``None``, wenn kein Signal (Text, andere Zahlen,
    Matrix). Seit 1.6.5: Felder vom Typ bool und Zahlenfelder vektorisiert geprüft, nur object-Felder,
    gemischte Listen und Einzelwerte Element für Element (bis 1.6.4 jedes Element als Python-Objekt); gleiche
    Annahme und gleiche Werte (True/False, 0/1, NA = None, pd.NA, NaN)."""
    import pandas as pd
    if v is None or isinstance(v, (str, bytes, Mapping, pd.DataFrame)) or (isinstance(v, np.ndarray) and v.ndim > 1):
        return None
    a = None
    if isinstance(v, pd.Series):
        if isinstance(v.dtype, pd.CategoricalDtype):
            return None
        a = v.to_numpy()
    elif isinstance(v, np.ndarray):
        a = v.ravel()
    elif isinstance(v, (list, tuple)):
        try:
            a = np.asarray(v)
        except (ValueError, TypeError):
            a = None
        if a is not None and a.ndim != 1:
            a = None
        arr = list(v)
    else:
        arr = [v]
    if a is not None:
        k = a.dtype.kind
        if k == "b":
            return a.astype(bool, copy=False), np.zeros(a.size, dtype=bool)
        if k in "iu":
            if not bool(((a == 0) | (a == 1)).all()):
                return None
            return a == 1, np.zeros(a.size, dtype=bool)
        if k == "f":
            na = np.isnan(a)
            if not bool((na | (a == 0) | (a == 1)).all()):
                return None
            return a == 1, na
        arr = a.tolist() if k != "O" else list(a)
    vals = np.zeros(len(arr), dtype=bool)
    na = np.zeros(len(arr), dtype=bool)
    for i, e in enumerate(arr):
        if _isna1(e):
            na[i] = True
        elif isinstance(e, (bool, np.bool_)):
            vals[i] = bool(e)
        elif isinstance(e, (int, float, np.integer, np.floating)) and e in (0, 1):
            vals[i] = bool(e)
        else:
            return None
    return vals, na


def _sig_comb(vs, conj):
    """Elementweise all (conj) bzw. any mit NA wie R; Ergebnis als object-Feld aus True/False/None. Seit 1.6.5
    über die Masken (Wert, NA) statt Element für Element."""
    V = np.column_stack([v for v, _ in vs])
    N = np.column_stack([m for _, m in vs])
    anyna = N.any(axis=1)
    if conj:
        dec = (~V & ~N).any(axis=1)           # ein sicheres False entscheidet
        res, na = ~dec & ~anyna, ~dec & anyna
    else:
        dec = (V & ~N).any(axis=1)            # ein sicheres True entscheidet
        res, na = dec, ~dec & anyna
    out = res.astype(object)
    out[na] = None
    return out


quiet_fp(globals(), __all__ + ["_roll_mean", "_roll_var", "_roll_cov", "_ema", "_sig_out"])


# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (Skizze S1;
# R r/R/signals.R) ---

def signal_threshold(x=None, *, buy=None, sell=None, band=0, lag=0, trading=None, data=None, column=None):
    """Schwellensignal für Indikatoren (seit 1.6.6; R ``signal_threshold``).

    Pegel wie die übrigen ``signal_*``: Kaufsignal, solange der Wert auf der Kaufseite liegt, Verkaufssignal, solange
    er auf der Verkaufsseite liegt, dazwischen beide ``False`` (Hysterese). Die Richtung folgt aus den Schwellen:
    ``buy < sell`` kauft unterhalb (z. B. RSI ``buy=30, sell=70``: Kauf bei ``x <= 30 - band``, Verkauf bei
    ``x > 70 + band``), ``buy > sell`` oberhalb (Kauf bei ``x >= buy + band``, Verkauf bei ``x < sell - band``).
    Gleichheit mit der Kaufschwelle kauft, mit der Verkaufsschwelle verkauft nicht. ``buy == sell`` ist ein Fehler.
    ``band >= 0`` in Einheiten von ``x``. Eingabe (Vektor ``x`` mit ``trading`` oder Tabelle ``data`` mit
    ``column``), Handelstage und ``lag`` (Handelstage) wie bei :func:`signal_sma`; NA ergibt ``False``.

    Rückgabe: ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x``.

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(0, 0.01, 300))
        sig = simlev.signal_threshold(simlev.indicator_rsi(x), buy=30, sell=70)
    """
    fn = "signal_threshold"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    if buy is None:
        chk_stop("fehlt", fn, "buy")
    buy = chk_num1(buy, fn, "buy")
    if sell is None:
        chk_stop("fehlt", fn, "sell")
    sell = chk_num1(sell, fn, "sell")
    if buy == sell:
        chk_stop("i2.buy_sell", fn)
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)

    def f(v):
        with np.errstate(invalid="ignore"):
            if buy < sell:
                return v <= buy - band, v > sell + band
            return v >= buy + band, v < sell - band
    return _sig_run(xv, mask, lag, f)


def signal_cross(x=None, *, y=None, band=0, lag=0, trading=None, data=None, column=None):
    """Kreuzungssignal zweier Reihen (seit 1.6.6; R ``signal_cross``).

    Kauf, solange ``x >= y + |y| band / 100``, Verkauf, solange ``x < y - |y| band / 100`` (Band relativ zu ``|y|``;
    für ``y >= 0`` dieselbe Rechnung ``y (1 ± band/100)`` wie :func:`signal_crossover`), z. B.
    Kurs gegen ein gleitendes Mittel oder MACD gegen seine Signallinie. ``y`` (Pflicht): bei einem Vektor ``x``
    Zahlen gleicher Länge, bei einer Tabelle der Name einer Kursspalte von ``data``. Verglichen wird Zeile für Zeile
    (auch gegen eine Spalte ``y``, die sich selten ändert); nur ``lag`` zählt die Handelstage von ``x`` bzw.
    ``column`` (wie bei :func:`signal_sma`; an den übrigen Zeilen gilt dann das Signal des vorigen Handelstags). NA
    in ``x`` oder ``y`` ergibt ``False``.

    Rückgabe: ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x``.
    """
    from ._pruefen import chk_cols, chk_name1, chk_nofactor
    from .data_prep import _e5_numcols
    from . import indicators as _ind
    fn = "signal_cross"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    if y is None:
        chk_stop("fehlt", fn, "y")
    if tab:
        y = chk_name1(y, fn, "y")
        chk_cols(data, [y], fn)
        _e5_numcols(data, [y], fn)
        yv = _as_numeric(data[y])
    else:
        chk_nofactor(y, fn, "y")
        yv = _ind._reihe(y, fn, "y", None, xv.size)
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    # seit 1.6.6: Vergleich Zeile für Zeile (auch gegen eine Spalte y, die sich selten ändert); nur lag zählt
    # Handelstage von x (dann gilt an den übrigen Zeilen das Signal des vorigen Handelstags)
    if lag == 0:
        mask = None
    xa = np.asarray(xv, dtype=np.float64)
    ya = np.asarray(yv, dtype=np.float64)
    b = band / 100

    def f(i):
        a, c = xa[i], ya[i]
        with np.errstate(invalid="ignore"):
            up = np.where(c >= 0, c * (1 + b), c * (1 - b))
            lo = np.where(c >= 0, c * (1 - b), c * (1 + b))
            return a >= up, a < lo
    return _sig_run(np.arange(xa.size), mask, lag, f)

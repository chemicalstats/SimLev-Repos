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
from . import _warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.6.7)

import math
from collections.abc import Mapping

import numpy as np

from . import _ext
from ._r.fmt import NA_REAL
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


def _sig_ema_na(x, fn):
    """Hinweis bei fehlenden Kursen für den exponentiellen Durchschnitt (seit 1.6.5)."""
    i = np.flatnonzero(np.isnan(np.asarray(x, dtype=np.float64)))
    if i.size:
        import warnings
        _sw.warn(chk_msg("b2.ema_na", fn, int(i[0]) + 1), UserWarning, stacklevel=3)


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
    """EMA der Signale (seit 1.6.6 von der ersten vorhandenen Zeile bis vor den nächsten fehlenden Wert, danach NA; mit
    unendlichen Kursen wie ``_ema``; seit 1.6.7 im Kern, research_vec op 62 Art 0; R ``.sig_ema``)."""
    x = np.asarray(_as_numeric(x), dtype=np.float64)
    return _tsp_rv(0, x, [float(n), 0.0], x.size)


def _ema(x, n):
    """Exponentieller gleitender Durchschnitt (Start mit dem einfachen Mittel der ersten ``n`` Werte; seit 1.6.5
    nach führenden NA; seit 1.6.7 im Kern, research_vec op 62 Art 0)."""
    x = np.asarray(x, dtype=np.float64)
    return _tsp_rv(0, x, [float(int(n)), 1.0], x.size)


def _tsp_rv(art, x, par, nout):
    """Übrige Rechnungen von signals, tactical, planning und tax_tariff im Kern (seit 1.6.7, research_vec op 62; Arten
    in ``core/research_core_impl.h``)."""
    from ._signals_core import research_vec
    return research_vec(62, np.asarray(x, dtype=np.float64).ravel(), [float(art)] + [float(p) for p in par], int(nout))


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
    """Signale um ``lag`` Zeilen verzögern und NA bereinigen (seit 1.6.4: ``lag`` ab der Länge ergibt nur False; seit
    1.6.7 im Kern ``sl_sig_run``)."""
    buy = _sig_clean(buy)
    sell = _sig_clean(sell)
    ob = np.empty(buy.size, dtype=bool)
    os_ = np.empty(buy.size, dtype=bool)
    _ext.slc_sig_run(None, buy, sell, max(0, int(lag)), 0.0, ob, os_)
    return {"buy": ob, "sell": os_}


class _SigEin(tuple):
    """Eingabe der Signale (seit 1.6.7): Tupel (Kurse, Tabelle ja/nein, Tabelle) mit den Merkmalen ``zeile``
    (Rastertage der Zeilen bei der Rolle "stufe", sonst None) und ``data0`` (Tabelle des Aufrufs)."""


def _sig_in_head(fn, x, data, column, extra=None):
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
        inp = _SigEin((_as_numeric(x), False, None))
        inp.zeile, inp.data0, inp.folge = None, None, None
        return inp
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
    # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); buy/sell in der Folge von data (_sig_aus)
    from .data_prep import _sl_sort_rows
    data, folge = _sl_sort_rows(data, fn)
    xv, d1, zeile = _as_numeric(data[column]), data, None
    # seit 1.6.7 Rolle "stufe" (series_roles): Fenster und lag in Kalendertagen über das Kalenderraster des Kerns
    # (sl_kal_raster; Wert gilt bis zum nächsten, davor NA), Ergebnis an den Zeilen (_sig_aus); stehen Tage doppelt,
    # zählen die Zeilen mit dem Vorwert in Lücken (R .sig_in_head)
    from .data_prep import _days, _e5_data_dates, _rolle
    if _rolle(data, column) == "stufe" and len(data):
        from ._util import _kal_raster, _kal_spalte
        day = _days(_e5_data_dates(data, fn, fn + ": data$date"))
        sp = [column]
        if isinstance(extra, str) and extra != column and extra in [str(c) for c in data.columns] and \
                _is_zahlen_spalte(data[extra]):
            sp.append(extra)
        rr = _kal_raster(day, [_as_numeric(data[k]) for k in sp])
        if rr is not None:
            z, XG, tage = rr
            d1 = pd.DataFrame({"date": pd.to_datetime(tage, unit="D")})
            for k, v in zip(sp, XG):
                d1[k] = v
            d1.attrs["roles"] = {column: "stufe"}
            xv, zeile = np.asarray(d1[column], dtype=np.float64), z
        else:
            xv = _kal_spalte(xv, 2, 1)   # Rolle stufe, LOCF ohne Rückwärtsfüllen
    inp = _SigEin((xv, True, d1))
    inp.zeile, inp.data0, inp.folge = zeile, data, folge
    return inp


def _is_zahlen_spalte(v):
    """Zahlenspalte (keine Kategorie, kein Text, kein Wahrheitswert) für das Kalenderraster der zweiten Reihe."""
    import pandas as pd
    return pd.api.types.is_numeric_dtype(v) and not pd.api.types.is_bool_dtype(v) and \
        not isinstance(v.dtype, pd.CategoricalDtype)


def _sig_aus(inp, res, lag=0, lag_column=None):
    """Ergebnis an den Zeilen von data (Rolle "stufe": Rastertage der Zeilen) und lag in Handelstagen der Spalte
    ``lag_column`` (seit 1.6.7; Handelstage wie die Indikatoren im Modus auto, Regel "nur mit Wert"; R .sig_aus)."""
    z = inp.zeile
    if z is not None:
        res = {"buy": np.asarray(res["buy"])[z], "sell": np.asarray(res["sell"])[z]}
    from .data_prep import _sl_zurueck
    if lag_column is None:
        return _sl_zurueck(res, getattr(inp, "folge", None))
    from . import indicators as _ind
    from .data_prep import _days, _e5_data_dates
    d0 = inp.data0
    day = _days(_e5_data_dates(d0, "signal", "data$date"))
    mk, _, _ = _ind._mask(_as_numeric(d0[lag_column]), _ind._filled(d0, lag_column, day), day, _ind._MASK["auto"],
                          _ind._HANDEL["wert"])
    m = mk != 0
    ob = np.empty(m.size, dtype=bool)
    os_ = np.empty(m.size, dtype=bool)
    _ext.slc_sig_run(m, np.ascontiguousarray(np.asarray(res["buy"], dtype=bool)[m]),
                     np.ascontiguousarray(np.asarray(res["sell"], dtype=bool)[m]), int(lag), 0.0, ob, os_)
    return _sl_zurueck({"buy": ob, "sell": os_}, getattr(inp, "folge", None))


def _sig_lag_pruefen(fn, inp, lag, lag_column):
    """``lag_column`` prüfen (seit 1.6.7; R .sig_lag_pruefen): nur mit Tabelle, Name einer Zahlenspalte von data;
    Rückgabe: lag für den Kern (0, wenn lag in den Handelstagen von ``lag_column`` zählt). Seit 1.6.7 nach den
    Prüfungen ein Hinweis bei ``lag = 0`` (Handel zum Schlusskurs des Signals; die Zahlen ändern sich nicht)."""
    from ._util import _message
    if lag_column is not None:
        from ._pruefen import chk_cols, chk_name1
        from .data_prep import _e5_numcols
        if not inp[1]:
            chk_stop("kal.lag_column", fn)
        lag_column = chk_name1(lag_column, fn, "lag_column")
        chk_cols(inp.data0, [lag_column], fn)
        _e5_numcols(inp.data0, [lag_column], fn)
    if lag == 0:
        _message(chk_msg("k.lag0", fn))
    return lag if lag_column is None else 0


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
        from .data_prep import _rolle
        # seit 1.6.7 Rolle "stufe": alle Tage mit Wert (Kalenderraster aus _sig_in_head), ohne Hinweise
        if _rolle(data, column) == "stufe":
            mask, _, ppy = _ind._mask(xv, None, day, _ind._MASK["all"], _ind._HANDEL["wert"])
            return (mask != 0, ppy, None) if mit_muster else (mask != 0, ppy)
        # seit 1.6.7 ist eine Zeile ohne Kurs (NA, NaN) kein Handelstag (Regel "nur mit Wert"), mit Hinweis
        mask, cn, ppy = _ind._mask(xv, _ind._filled(data, column, day), day, _ind._MASK["auto"], _ind._HANDEL["wert"])
        # seit 1.6.6 Hinweis bei auffällig vielen Werktagen mit unverändertem Kurs (ruhige Reihe; Ergebnis unverändert)
        # seit 1.6.7 Werktage und Bedingung im Kern (research_vec op 62 Art 1); nur für eine Spalte ohne Rolle
        k = cn[2]
        h = _tsp_rv(1, day, [0, k, 0, 0], 3)
        if h[0] == 1 and _rolle(data, column) is None:
            _message(chk_msg("bs.hinweis_ruhig", fn, column, k, int(h[1])))
        if cn[5] > 0:
            _message(chk_msg("i1a.hinweis_ohne_kurs", fn, column, cn[5]))
        return (mask != 0, ppy, None) if mit_muster else (mask != 0, ppy)
    if trading is not None:
        t = _ind._logical(trading, xv.size)
        if t is None:
            chk_stop("i1a.trading", fn)
        return (t, _NAN, None) if mit_muster else (t, _NAN)
    _, cn, _ = _ind._mask(xv, None, None, _ind._MASK["vektor"])
    # seit 1.6.7 Bedingung im Kern (research_vec op 62 Art 1)
    h = _tsp_rv(1, [], [1, 0, cn[3], cn[4]], 3)
    if h[0] == 1:
        _message(chk_msg("i1a.hinweis_muster", fn, cn[3], cn[4]))
    # muster: Wochenendmuster erkannt (True), sicher keins (False, ab 4 Wochen), sonst None
    return (None, _NAN, (None if math.isnan(h[2]) else bool(h[2] == 1))) if mit_muster else (None, _NAN)


# Seit 1.6.7 im Kern (sl_sig_signal, core/slc_sig.cpp; R .sig_kern): Bedingungen der Art auf den Handelstagen (x, y:
# Werte der Handelstage, par: Schwellen), lag in Handelstagen, dann auf alle Zeilen fortgeschrieben (vor dem ersten
# Handelstag False). _sig_tage: Werte der Handelstage (mask None = alle Zeilen)
_SIG_ART = {"band": 1, "momentum": 2, "schwelle": 3, "kreuz": 4, "drawdown": 5}


def _sig_tage(x, mask):
    x = np.asarray(x, dtype=np.float64)
    return np.ascontiguousarray(x if mask is None else x[np.asarray(mask, dtype=bool)])


def _sig_kern(art, mask, lag, x, y, par):
    # seit 1.6.7 Gleichstandsregel an (vorletztes Argument 1; der Kern wendet sie auf Kurs gegen Mittel bzw. y an)
    h = None if mask is None else np.ascontiguousarray(mask, dtype=bool)
    n = len(x) if h is None else h.size
    buy = np.empty(n, dtype=np.int32)
    sell = np.empty(n, dtype=np.int32)
    _ext.slc_sig_signal(_SIG_ART[art], h, np.ascontiguousarray(x, dtype=np.float64),
                        None if y is None else np.ascontiguousarray(y, dtype=np.float64),
                        np.array([float(v) for v in par], dtype=np.float64), int(lag), 1.0, buy, sell)
    return {"buy": buy != 0, "sell": sell != 0}


def signal_sma(x=None, n=200, *, band=0, lag=0, trading=None, data=None, column=None, lag_column=None):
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
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading: Seit 1.6.6: nur bei einem Vektor ``x``: Handelstage als logischer Vektor ohne NA, ein Wert je Zeile
            (z. B. ``series_trading_days(data, "spx")``). Gerechnet wird nur auf den Handelstagen (Fenster, ``lag`` und
            Rendite in Handelstagen), an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor ``False``).
            Standard ``None``: alle Zeilen.
        data, column: Seit 1.6.6: Tabelle mit Spalte ``date`` und der Kursspalte ``column`` statt ``x``. Handelstage
            wie bei den Indikatoren: Attribut ``filled`` aus ``series_align``, ohne ``filled`` bei Kalendertagsdaten mit
            Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage, seit 1.7.0 auch Zeilen ohne Kurs (``NaN``;
            Hinweis mit Spalte und Zahl); Rechnung wie bei ``trading``. Ergebnis eine Zeile je Zeile von ``data``. Seit
            1.7.0 zählen Fenster und ``lag`` bei einer Spalte mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein
            Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten, gerechnet wird auf allen
            Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von ``data``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).
        Seit 1.7.0 ergibt ein Gleichstand von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem
        konstanten Kurs) weder ein Kauf- noch ein Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten
        Reihe also der Startzustand des verwendenden Bausteins (:func:`simulation`: ohne Bestand, das Geld wartet auf
        das Kaufsignal; :func:`signal_state`: ``initial``).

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    return _sig_aus(inp, _sig_kern("band", mask, lk, x, _sig_sma(x, n), (band,)), lag, lag_column)


def signal_ema(x=None, n=200, *, band=0, lag=0, trading=None, data=None, column=None, lag_column=None):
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
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).
        Seit 1.7.0 ergibt ein Gleichstand von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem
        konstanten Kurs) weder ein Kauf- noch ein Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten
        Reihe also der Startzustand des verwendenden Bausteins (:func:`simulation`: ohne Bestand, das Geld wartet auf
        das Kaufsignal; :func:`signal_state`: ``initial``).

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    _sig_ema_na(x, fn)
    return _sig_aus(inp, _sig_kern("band", mask, lk, x, _sig_ema(x, n), (band,)), lag, lag_column)


def signal_crossover(x=None, fast=50, slow=200, *, type=("sma", "ema"), band=0, lag=0, trading=None, data=None,
                     column=None, lag_column=None):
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
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.

    Returns:
        ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x`` (NA als ``False``).
        Seit 1.7.0 ergibt ein Gleichstand von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem
        konstanten Kurs) weder ein Kauf- noch ein Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten
        Reihe also der Startzustand des verwendenden Bausteins (:func:`simulation`: ohne Bestand, das Geld wartet auf
        das Kaufsignal; :func:`signal_state`: ``initial``).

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    fast = _sig_win(fast, fn, "fast")
    slow = _sig_win(slow, fn, "slow")
    type_ = _match_arg(chk_scalar(type), ("sma", "ema"), "type", fn="signal_crossover")
    if fast >= slow:
        chk_stop("b2b.m_signal_crossover")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    if type_ == "ema":
        _sig_ema_na(x, fn)
    ma = _sig_sma if type_ == "sma" else _sig_ema
    return _sig_aus(inp, _sig_kern("band", mask, lk, ma(x, fast), ma(x, slow), (band,)), lag, lag_column)


def signal_momentum(x=None, n=250, *, threshold=0, band=0, lag=0, trading=None, data=None, column=None,
                    lag_column=None):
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
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n")
    threshold = chk_num1(threshold, fn, "threshold")
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_aus(inp, _sig_kern("momentum", mask, lk, _sig_tage(xv, mask), None, (n, threshold, band)), lag,
                    lag_column)


def signal_drawdown(x=None, sell_dd=20, buy_dd=10, *, window=None, lag=0, trading=None, data=None, column=None,
                    lag_column=None):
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
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    sell_dd = chk_num1(sell_dd, fn, "sell_dd", lo=0, lo_open=True, hi=100)
    buy_dd = chk_num1(buy_dd, fn, "buy_dd", lo=0, lo_open=True, hi=100)
    window = _sig_win(window, fn, "window", null_ok=True)
    lag = _sig_win(lag, fn, "lag", lo=0)
    if buy_dd > sell_dd:
        chk_stop("b2b.m_signal_drawdown")
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    # NA unterbricht das Hoch nicht (nur die eigene Zeile ohne Signal); laufendes Hoch seit 1.6.7 im Signal-Kern, mit
    # window seit 1.6.3 gleitendes Maximum im Kern (O(m); gleiche Werte gewinnt das erste wie R max())
    peak = None
    if window is not None:
        peak = np.empty(x.size)
        _ext.roll_max_core(np.ascontiguousarray(np.where(np.isnan(x), -math.inf, x), dtype=np.float64),
                           min(int(window), max(x.size, 1)), 0, peak)
    return _sig_aus(inp, _sig_kern("drawdown", mask, lk, x, peak, (sell_dd, buy_dd)), lag, lag_column)


def signal_volatility(x=None, n=20, *, threshold=25, band=0, ppy=None, lag=0, trading=None, data=None, column=None,
                      lag_column=None):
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
            Standard ``None``: mit ``data`` die Handelstage je Jahr aus den ganzen Daten (frühe Werte ändern sich
            also, wenn Daten angehängt werden; für Werte ohne Vorgriff ``ppy`` fest angeben); bei einem Vektor seit
            1.7.0 der gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6 365.25, mit ``trading`` Pflicht).
        lag: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
            ersten ``lag`` Zeilen sind ``False``. Seit 1.7.0 zählen Fenster und ``lag`` bei einer Spalte ``column``
            mit der Rolle ``"stufe"`` (``series_roles``, z. B. ein Zins) Kalendertage: der Wert gilt an jedem
            Kalendertag bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten
            Zeile, das Ergebnis gilt an den Zeilen von ``data``.
            Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird;
            diesen Kurs kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer
            Probe mit leicht trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters
            mit ``lag = 0`` im Median 5,5 Prozentpunkte über ``lag = 1``. Empfohlen ist ``lag = 1`` (Handel am
            Folgetag wie in ``tactical_simulation()``); seit 1.7.0 gibt ``lag = 0`` einen Hinweis, die Zahlen bleiben
            gleich.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt (Handelstage
            wie bei den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
            Standard ``None`` = Handelstage von ``column``.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.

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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    inp = _sig_in_head(fn, x, data, column)
    x, tab, data = inp
    n = _sig_win(n, fn, "n", lo=2)                 # seit 1.6.5: n >= 2, Kurse > 0
    threshold = chk_num1(threshold, fn, "threshold", lo=0)
    band = chk_num1(band, fn, "band", lo=0)
    ppy = chk_num1(ppy, fn, "ppy", lo=0, lo_open=True, null_ok=True)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    with np.errstate(invalid="ignore"):
        if (x <= 0).any():
            chk_stop("b2.kurs_positiv", fn)
    mask, ppy_t, muster = _sig_in_mask(fn, x, tab, trading, data, column, mit_muster=True)
    # ppy: None bei einer Tabelle aus den Handelstagen; seit 1.6.7 bei einem Vektor (mit und ohne trading) der
    # gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6 365.25, mit trading Pflicht)
    if ppy is None:
        if tab:
            if len(x) and not math.isfinite(ppy_t):
                chk_stop("i1a.ppy_unbestimmt", fn, column)
            ppy = ppy_t
        else:
            ppy = 252.0
            from ._util import _message
            _message(chk_msg("kal.ppy_vektor", fn))
    # Volatilität der Log-Renditen auf den Handelstagen und Vergleiche (v <= threshold - band, v > threshold + band)
    # seit 1.6.7 im Kern (sig_volatility, core/indicator_signal.h)
    # seit 1.6.7 ergibt ein Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis
    # 1.6.6 still Rendite 0)
    from .indicators import _sig_cond
    z, nf = _sig_cond(x, mask, n, ppy, threshold, band, lk)
    if nf > 0:
        _sw.warn(chk_msg("kal.sig_fehlrendite", fn, nf), UserWarning, stacklevel=2)
    return _sig_aus(inp, z, lag, lag_column)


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
          in Prozent p. a.: Kauf bis ``threshold - band``, Verkauf über ``threshold + band``. Seit 1.7.0 ergibt ein
          Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still
          Rendite 0).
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
    op = _match_arg(chk_scalar(op), ("and", "or"), "op", fn="signal_combine")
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
    # seit 1.6.7 im Kern (sl_sig_combine, dreiwertig wie R &, |, all, any); mit NA in einer Eingabe als object-Feld
    ob, nb = _sig_comb(vb, op == "and")
    os_, ns = _sig_comb(vs, op != "and")
    if nb or ns:
        return {"buy": _sig_obj(ob), "sell": _sig_obj(os_)}
    return {"buy": ob == 1, "sell": os_ == 1}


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
    """Elementweise all (conj) bzw. any mit NA wie R im Kern (sl_sig_combine); (Werte 0/1/NA als int32, NA dabei)."""
    n = vs[0][0].size
    V = np.empty((len(vs), n), dtype=np.float64)
    for j, (v, m) in enumerate(vs):
        V[j] = v
        V[j][m] = np.nan
    out = np.empty(n, dtype=np.int32)
    na = _ext.slc_sig_combine(V, len(vs), bool(conj), out)
    return out, na


def _sig_obj(o):
    """Ergebnis mit NA als object-Feld aus True/False/None."""
    out = (o == 1).astype(object)
    out[o == np.iinfo(np.int32).min] = None
    return out


quiet_fp(globals(), __all__ + ["_roll_mean", "_roll_var", "_roll_cov", "_ema", "_sig_out"])


# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (
# R r/R/signals.R) ---

def signal_threshold(x=None, *, buy=None, sell=None, band=0, lag=0, trading=None, data=None, column=None,
                     lag_column=None):
    """Schwellensignal für Indikatoren (seit 1.6.6; R ``signal_threshold``).

    Pegel wie die übrigen ``signal_*``: Kaufsignal, solange der Wert auf der Kaufseite liegt, Verkaufssignal, solange
    er auf der Verkaufsseite liegt, dazwischen beide ``False`` (Hysterese). Die Richtung folgt aus den Schwellen:
    ``buy < sell`` kauft unterhalb (z. B. RSI ``buy=30, sell=70``: Kauf bei ``x <= 30 - band``, Verkauf bei
    ``x > 70 + band``), ``buy > sell`` oberhalb (Kauf bei ``x >= buy + band``, Verkauf bei ``x < sell - band``).
    Gleichheit mit der Kaufschwelle kauft, mit der Verkaufsschwelle verkauft nicht. ``buy == sell`` ist ein Fehler.
    ``band >= 0`` in Einheiten von ``x``. Eingabe (Vektor ``x`` mit ``trading`` oder Tabelle ``data`` mit
    ``column``), Handelstage und ``lag`` (Handelstage; seit 1.7.0 bei der Rolle ``"stufe"`` Kalendertage) und
    ``lag_column`` (seit 1.7.0) wie bei :func:`signal_sma`; NA ergibt ``False``.

    Rückgabe: ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x``.

    Args:
        x: Numerischer Vektor, z. B. ein Indikator (``indicator_rsi(p)``) oder Kurse; fehlende Werte erlaubt. Seit
            1.6.6 auch die Tabelle (wie ``data``, Spalte über ``column``).
        buy, sell: Pflicht: Kauf- und Verkaufsschwelle in Einheiten von ``x`` (verschieden). ``buy < sell``: kaufen
            unterhalb (z. B. RSI 30/70); ``buy > sell``: kaufen oberhalb (z. B. Momentum 0,05/−0,05).
        band: Hysterese (Standard 0, ≥ 0) in Einheiten von ``x`` um die Schwellen.
        lag: Verzögerung der Signale in Handelstagen (Standard 0); seit 1.7.0 bei einer Spalte ``column`` mit der
            Rolle ``"stufe"`` in Kalendertagen. Mit ``lag = 0`` handelt eine Simulation zum Schlusskurs des Tages, aus
            dem das Signal berechnet wird (Blick in die Zukunft); empfohlen ist ``lag = 1``, ``lag = 0`` gibt seit 1.7.0
            einen Hinweis.
        trading, data, column: Eingabeform und Handelstage wie bei ``signal_sma``.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt; an den
            übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard ``None`` = Handelstage von
            ``column``.

    Beispiel::

        import numpy as np, simlev
        x = 100 * np.cumprod(1 + np.random.default_rng(1).normal(0, 0.01, 300))
        sig = simlev.signal_threshold(simlev.indicator_rsi(x), buy=30, sell=70)
    """
    fn = "signal_threshold"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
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
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_aus(inp, _sig_kern("schwelle", mask, lk, _sig_tage(xv, mask), None, (buy, sell, band, buy < sell)),
                    lag, lag_column)


def signal_cross(x=None, *, y=None, band=0, lag=0, trading=None, data=None, column=None, lag_column=None):
    """Kreuzungssignal zweier Reihen (seit 1.6.6; R ``signal_cross``).

    Kauf, solange ``x >= y + |y| band / 100``, Verkauf, solange ``x < y - |y| band / 100`` (Band relativ zu ``|y|``;
    für ``y >= 0`` dieselbe Rechnung ``y (1 ± band/100)`` wie :func:`signal_crossover`), z. B.
    Kurs gegen ein gleitendes Mittel oder MACD gegen seine Signallinie. ``y`` (Pflicht): bei einem Vektor ``x``
    Zahlen gleicher Länge, bei einer Tabelle der Name einer Kursspalte von ``data``. Verglichen wird Zeile für Zeile
    (auch gegen eine Spalte ``y``, die sich selten ändert); nur ``lag`` zählt die Handelstage von ``x`` bzw.
    ``column`` (wie bei :func:`signal_sma`; an den übrigen Zeilen gilt dann das Signal des vorigen Handelstags;
    ``lag_column`` seit 1.7.0 wie bei :func:`signal_sma`). NA in ``x`` oder ``y`` ergibt ``False``.

    Rückgabe: ``{"buy": ..., "sell": ...}`` mit logischen Vektoren der Länge von ``x``. Seit 1.7.0 ergibt ein
    Gleichstand von ``x`` und ``y`` (relativ höchstens 1e-12 auseinander) weder ein Kauf- noch ein Verkaufssignal wie
    bei :func:`signal_sma`.

    Args:
        x: Numerischer Vektor (z. B. Kurse) oder seit 1.6.6 die Tabelle (wie ``data``, Spalte über ``column``).
        y: Pflicht: Vergleichsreihe; bei einem Vektor ``x`` ein Zahlenvektor gleicher Länge, bei einer Tabelle der
            Name einer Kursspalte von ``data``.
        band: Hysterese (Standard 0, ≥ 0) in Prozent von |y|.
        lag: Verzögerung der Signale in Handelstagen (Standard 0); wie bei ``signal_threshold``.
        trading, data, column: Eingabeform wie bei ``signal_sma``; ``signal_cross`` vergleicht Zeile für Zeile (auch
            gegen eine Spalte ``y``, die sich selten ändert); nur ``lag`` zählt die Handelstage von ``x`` bzw.
            ``column``.
        lag_column: Seit 1.7.0, nur mit ``data``: Spalte (Anlage), in deren Handelstagen ``lag`` zählt. Standard
            ``None`` = Handelstage von ``column``.


    Beispiel::

        import numpy as np, simlev
        rng = np.random.default_rng(1)
        p = 100 * np.cumprod(1 + rng.normal(0, 0.01, 300))
        m = simlev.indicator_macd(p)
        s = simlev.signal_cross(m["macd"].to_numpy(), y=m["signal"].to_numpy(), lag=1)
        print(int(np.nansum(np.asarray(s["buy"], dtype=float))))   # Tage mit Kaufsignal
    """
    from ._pruefen import chk_cols, chk_name1, chk_nofactor
    from .data_prep import _e5_numcols
    from . import indicators as _ind
    fn = "signal_cross"
    inp = _sig_in_head(fn, x, data, column, extra=y)
    xv, tab, data = inp
    if y is None:
        chk_stop("fehlt", fn, "y")
    if tab:
        y = chk_name1(y, fn, "y")
        chk_cols(inp.data0, [y], fn)
        _e5_numcols(inp.data0, [y], fn)
        yv = _as_numeric(data[y])
    else:
        chk_nofactor(y, fn, "y")
        yv = _ind._reihe(y, fn, "y", None, xv.size)
    band = chk_num1(band, fn, "band", lo=0)
    lag = _sig_win(lag, fn, "lag", lo=0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    # seit 1.6.6: Vergleich Zeile für Zeile (auch gegen eine Spalte y, die sich selten ändert); nur lag zählt
    # Handelstage von x (dann gilt an den übrigen Zeilen das Signal des vorigen Handelstags)
    if lk == 0:
        mask = None
    # Band relativ zu |y|: für y >= 0 wie signal_crossover y (1 ± band/100)
    return _sig_aus(inp, _sig_kern("kreuz", mask, lk, _sig_tage(xv, mask), _sig_tage(yv, mask), (band,)), lag,
                    lag_column)

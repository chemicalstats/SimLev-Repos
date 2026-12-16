"""Synthetische Anleihe-, Geldmarkt- und gesicherte Reihen (Gegenstück zu ``r/R/idx_bonds.R``).

- :func:`index_bond`  Total-Return-Index einer Anleihe konstanter
  Laufzeit aus einer Renditereihe (Swinkels 2019)
- :func:`index_money_market`      Geldmarkt-Index aus einem Tageszins (Act/360)
- :func:`index_currency_hedged`   währungsgesicherte Reihe (gedeckte Zinsparität)

Alle Zinsen in Prozent p. a.; Eingaben als Spaltenname, Vektor, Skalar oder
``DataFrame(date, value)`` (Stufenfunktion).
"""
from __future__ import annotations
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)

import numpy as np
import pandas as pd

from . import _ext
from ._idx_backcast import _fill_na, _resolve_series
from ._ipr_pruefen import quiet_fp
from ._kon_data_prep import _as_frame, _as_numeric
from ._gnu_data_prep import _days, _to_date
from ._idx_data_prep import _col
from ._ipr_pruefen import chk_cols, chk_df, chk_is_factor, chk_len, chk_name1, chk_num1, chk_numvec, chk_scalar, chk_stop, chk_msg


def _idx_data(data, fn):
    """data nur als Tabelle mit Spalte date (seit 1.6.4; R: .idx_data)."""
    chk_df(data, fn, "data")
    chk_cols(data, ["date"], fn)
    if chk_is_factor(data["date"]):   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
        chk_stop("spalte_faktor", fn, "date")
    if len(data) == 0:   # seit 1.6.4 Fehler (bis 1.6.3 Python-Fehler, R 100)
        chk_stop("zeilen_keine", fn, "data")
    # seit 1.6.5: Datum aufsteigend und ohne NA (bis 1.6.4 gingen negative Tageszahlen still ein)
    d = _days(_to_date(_col(_as_frame(data), "date"), "data$date"))
    if np.isnan(d).any() or (np.diff(d) < 0).any():
        chk_stop("e3.datum", fn)


def _step_start_warn(x, data, fn, arg, vorher=True):
    """Stufentabelle (``DataFrame(date, Wert)`` oder benannter Vektor mit Datumsnamen), die erst nach dem ersten
    Datentag beginnt: mit ``vorher=False`` (so rufen alle Funktionen) ein Hinweis, mit ``vorher=True`` eine Warnung
    (R ``.step_start_warn``); wie die Zeilen davor gerechnet werden, entscheidet der Aufrufer (mit
    ``vorher=False`` ohne Rückwärtsfüllen). Ungültige
    Tabellen meldet danach ``_resolve_series`` wie bisher."""
    from ._idx_data_prep import _is_named_numeric, _named_parts, _names_as_dates_optional
    from ._kon_data_prep import _names
    from ._kon_util import fmt_date
    first = None
    try:
        xf = _as_frame(x)
        if isinstance(xf, pd.DataFrame):
            if xf.shape[1] >= 2:
                nm = _names(xf)
                fd = _days(_to_date(_col(xf, "date" if "date" in nm else nm[0]), "x"))
                if fd.size and not np.isnan(fd).any():
                    first = float(fd.min())
        elif _is_named_numeric(x):
            nd = np.asarray(_names_as_dates_optional(_named_parts(x)[0]), dtype=np.float64)
            if nd.size and not np.isnan(nd).any():
                first = float(nd.min())
    except Exception:  # noqa: BLE001 - ungültige Tabelle: Meldung später in _resolve_series
        first = None
    if first is None:
        return
    try:
        d = _days(_to_date(_col(_as_frame(data), "date"), "x"))
    except Exception:  # noqa: BLE001
        return
    if not d.size or np.isnan(d).all():
        return
    d0 = float(np.nanmin(d))
    if first > d0:
        # seit 1.7.0 mit vorher = False Hinweis (kein Rückwärtsfüllen, Ergebnis davor NA) statt Warnung
        if not vorher:
            from ._gnu_util import _message
            _message(chk_msg("kal.stufe_vor", fn, arg, fmt_date(int(first)), fmt_date(int(d0))))
            return
        _sw.warn(chk_msg("a.stufe_spaet", fn, arg, fmt_date(int(first)), fmt_date(int(d0))), UserWarning,
                      stacklevel=3)


def _idx_ab(n, k0, rechne):
    """Seit 1.7.0 (Lückenregel): Indexreihe erst ab der ersten Zeile k0 (0-basiert, None = keine) mit allen Angaben
    (davor NaN, Startwert in k0); ``rechne(z)`` rechnet auf den Zeilen z (R ``.idx_ab``)."""
    if k0 is None:
        return np.full(n, np.nan)
    if k0 == 0:
        return rechne(slice(0, n))
    return np.concatenate([np.full(k0, np.nan), rechne(slice(k0, n))])


def _erste(maske):
    """Erste Zeile mit True (0-basiert) oder None."""
    k = np.flatnonzero(maske)
    return int(k[0]) if k.size else None


def _idx_numcol(data, col, fn):
    """Spalte numerisch (eine Spalte nur aus NA zählt als Zahlenspalte)."""
    from ._kon_sim_base import _column
    kind, arr = _column(data[col])
    if kind == "factor":
        chk_stop("spalte_faktor", fn, col)
    if not (kind == "numeric" or (kind == "logical" and all(v is None for v in arr))):
        chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))


def _no_factor(x, fn, arg):
    """keine Kategorie (pandas CategoricalDtype) als Angabe oder Tabellenspalte."""
    if chk_is_factor(x):
        chk_stop("faktor", fn, arg)
    if isinstance(x, pd.DataFrame):
        for c in x.columns:
            if isinstance(x[c].dtype, pd.CategoricalDtype):
                chk_stop("spalte_faktor", fn, str(c))


def _idx_rate(x, data, fn, arg):
    """Zinsangabe (R: .idx_rate): Spaltenname einer numerischen Spalte oder einzelne endliche Zahl; die übrigen
    Formen prüft _resolve_series. None (R NULL) fehlt; ein Wahrheitswert ist wie in R nicht interpretierbar."""
    if x is None:
        chk_stop("fehlt", fn, arg)
    _no_factor(x, fn, arg)
    x1 = chk_scalar(x)
    if isinstance(x1, str):
        chk_name1(x1, fn, arg)
        if x1 in [str(c) for c in data.columns]:
            _idx_numcol(data, x1, fn)
    elif isinstance(x1, (bool, np.bool_)):
        raise ValueError(chk_msg("m.resolve_series", arg, len(data)))
    elif isinstance(x1, (int, float, np.integer, np.floating)) or x1 is pd.NA:
        chk_num1(x1, fn, arg)

__all__ = ["index_bond", "index_money_market", "index_currency_hedged", "RVector"]


def _f64(x):
    """zusammenhängendes float64-Feld für den Kern"""
    return np.ascontiguousarray(x, dtype=np.float64)


class RVector(np.ndarray):
    """Numerischer Vektor mit R-Attributen (``x.attrs``, z. B. ``duration``)."""

    def __new__(cls, a, **attrs):
        obj = np.asarray(a, dtype=np.float64).view(cls)
        obj.attrs = dict(attrs)
        return obj

    def __array_finalize__(self, obj):
        if obj is None:
            return
        self.attrs = dict(getattr(obj, "attrs", {}))

    @property
    def duration(self):
        return self.attrs.get("duration")

    @property
    def convexity(self):
        return self.attrs.get("convexity")


def index_bond(data, yield_=None, *, maturity=10, coupon_frequency=1, method=("exact", "duration"), start=100, **kw):
    """Anleihe-Index aus Renditen (konstante Laufzeit).

    Bildet einen Total-Return-Index einer Staatsanleihe mit konstanter Restlaufzeit aus einer Renditereihe. An
    jedem Tag wird eine neue Par-Anleihe (Kupon = Rendite des Vortags) gekauft und am Folgetag zur neuen Rendite
    bewertet: r_t = P(y_t; c = y_{t-1}, M) - 1 + (1 + y_{t-1}/m)^(m Δt) - 1 mit m = coupon_frequency und Δt =
    Kalendertage seit der Vorzeile / 365.25 (seit 1.7.0 Kupon geometrisch: bei unveränderter Rendite wächst der Index
    mit der effektiven Rendite der Anleihe, unabhängig von der Zeilendichte; bis 1.6.6 linear y_{t-1} Δt). Mit
    ``method = "duration"`` wird die Kursänderung über modifizierte Duration und Konvexität angenähert, -D Δy +
    (1/2) C Δy^2 (wie bei Swinkels 2019) mit D und C zur Rendite des Vortags. Eine nicht ganzzahlige
    Kuponzahl n = M m geht unverändert als Exponent in Kurs, Duration und Konvexität ein (ohne Restperiode und
    Stückzins). Roll-down-Effekte entlang der Zinskurve und Kosten sind nicht
    enthalten. Das Ergebnis kann als Kursspalte (Niveau) in ``simulation()`` oder ``bootstrap_config()`` verwendet
    werden.

    Args:
        data: DataFrame mit Spalte ``date`` (Date oder umwandelbar, eine Zeile je Tag des gewünschten Index).
        yield_: ``yield`` (in Python ``yield_``, da ``yield`` ein Schlüsselwort ist): Rendite in Prozent p. a.
            (2.5 = 2,5 Prozent): Spaltenname, Vektor der Länge ``nrow(data)``, Skalar, ``data.frame(date, value)``
            (z. B. Monatswerte, Stufenfunktion ab Datum) oder benannter Vektor mit Datumsnamen. Je Kuponperiode muss
            die Rendite größer als -100 Prozent sein (``yield / coupon_frequency > -100``; seit 1.6.4 geprüft).
        maturity: Konstante Restlaufzeit in Jahren (Standard 10).
        coupon_frequency: Kupons je Jahr (Standard 1 = jährlich wie Bundesanleihen; 2 = halbjährlich wie
            US-Treasuries).
        method: ``"exact"`` (Standard, Neubewertung) oder ``"duration"`` (Duration-/Konvexitätsnäherung).
        start: Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit 1.6.4 geprüft: ``data`` nur
            als ``pandas.DataFrame`` mit Spalte ``date`` (mindestens eine Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), Zahlen endlich (Laufzeit, Kupons,
            Basis > 0), eine Spalte als Zinsangabe numerisch, ``None`` als Zins fehlt.
        **kw: nur ``yield`` (``**{"yield": …}``) als Schreibweise für ``yield_`` (``yield`` ist in Python ein
            Schlüsselwort); andere Namen sind ein Fehler.

    Returns:
        Numerischer Indexvektor (Niveau, Länge ``nrow(data)``) mit Attribut ``duration`` (modifizierte Duration
        der Par-Anleihe zur Rendite des jeweiligen Tages, in Jahren) und seit 1.6.5 ``convexity`` (Konvexität der
        Par-Anleihe zur Rendite des jeweiligen Tages, in Jahren², geschlossen wie beim Verfahren ``"duration"``;
        Zugriff ``x.attrs["convexity"]`` bzw. ``x.convexity``). Duration (und beim Verfahren ``"duration"`` die
        Konvexität) seit 1.6.4 geschlossen gerechnet, auf alle Stellen genau; bis 1.6.3 über zentrale Differenzen
        (relativer Fehler bis etwa 2e-6 bei 30 Jahren). Seit 1.6.5 muss ``date`` aufsteigend und ohne NA sein; der
        Kurs der Anleihe wird über ``log1p`` ohne Auslöschung bei sehr kleinen Renditen gerechnet (Änderung in den
        letzten Stellen); eine Stufentabelle als ``yield``, die erst nach dem ersten Datentag beginnt, ergibt einen
        Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.

    Literatur:
        Swinkels, L. (2019), Treasury Bond Return Data Starting in 1962, Data 4(3), 91.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 400
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["y10"] = 2 + np.cumsum(rng.normal(0, 0.03, n))
        b = simlev.index_bond(d, yield_="y10", maturity=10, coupon_frequency=1)
        print(b[-1])
    """
    from ._ipr_pruefen import _match_arg
    if "yield" in kw:
        yield_ = kw.pop("yield")
    if kw:
        raise TypeError("unused argument(s): %s" % ", ".join(kw))
    fn = "index_bond"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, fn)
    if _o is not None:
        return _sl_zurueck(index_bond(data, yield_=yield_, maturity=maturity, coupon_frequency=coupon_frequency, method=method, start=start), _o)
    _idx_data(data, fn)
    _idx_rate(yield_, data, fn, "yield")
    maturity = chk_num1(maturity, fn, "maturity", lo=0, lo_open=True)
    coupon_frequency = chk_num1(coupon_frequency, fn, "coupon_frequency", lo=0, lo_open=True)
    start = chk_num1(start, fn, "start", lo=0, lo_open=True)
    method = _match_arg(chk_scalar(method), ("exact", "duration"), "method", fn="index_bond")
    data = _as_frame(data)
    # seit 1.7.0 Lückenregel: Rendite vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung), in
    # Lücken der Vorwert (Spalte und Tabelle gleich); Index ab der ersten Zeile mit Rendite
    _step_start_warn(yield_, data, fn, "yield", vorher=False)
    y = _f64(_resolve_series(yield_, data, "yield", vorher=False))
    d = _f64(_days(_to_date(_col(data, "date"), "data$date")))
    # seit 1.7.0 im Kern (sl_idx_bond, core/slc_idx_idx.cpp): Kurs, Kupon, Index, Duration und Konvexität je Tag
    n = len(y)
    dur, cvx = np.full(n, np.nan), np.full(n, np.nan)

    def rechne(z):
        m = len(y[z])
        o, du, cv = np.empty(m), np.empty(m), np.empty(m)
        bad = _ext.slc_idx_bond(_f64(y[z]), _f64(d[z]), float(maturity), float(coupon_frequency), method == "exact",
                                float(start), o, du, cv)
        # seit 1.6.4: Renditen von -100 % je Kuponperiode oder weniger ablehnen (R wie Julia)
        if bad:
            chk_stop("ut1.rendite", fn)
        dur[z] = du
        cvx[z] = cv
        return o
    out = _idx_ab(n, _erste(~np.isnan(y)), rechne)
    return RVector(out, duration=dur, convexity=cvx)


def index_money_market(data, rate, *, spread=0, basis=360, start=100):
    """Geldmarkt-Index aus einem Tageszins: ``I_t = I_{t-1} (1 + (i_{t-1} - s)/100 Δt/B)``.

    Bildet einen Geldmarkt- bzw. Tagesgeld-Index (Niveau) aus einem Zinssatz, z. B. ESTR oder EFFR, als Kursspalte
    für ``simulation()``: I_t = I_{t-1} · (1 + (i_{t-1} - s)/100 · Δt/B) mit Zins i des Vortags, Abschlag s (z. B.
    Fondskosten), Kalendertagen Δt seit der Vorzeile und Tagesbasis B (Act/360).

    Seit 1.6.5 muss ``date`` aufsteigend und ohne NA sein (sonst Fehler); eine Stufentabelle als ``rate``, die erst
    nach dem ersten Datentag beginnt, ergibt einen Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile
    mit Wert.

    Args:
        data: DataFrame mit Spalte ``date`` (eine Zeile je Indextag).
        rate: Zins in Prozent p. a. (3 = 3 Prozent): Spaltenname, Vektor der Länge ``nrow(data)``, Skalar,
            ``data.frame(date, value)`` (Stufenfunktion ab Datum) oder benannter Vektor mit Datumsnamen.
        spread: Abschlag in Prozent p. a. (Standard 0), auf derselben Tagesbasis wie der Zins.
        basis: Tagesbasis (Standard 360; üblich 360 oder 365).
        start: Startwert des Index in der ersten Zeile (Standard 100; > 0). Seit 1.6.4 geprüft: ``data`` nur
            als ``pandas.DataFrame`` mit Spalte ``date`` (mindestens eine Datenzeile; seit 1.6.4 ist 0 Zeilen ein Fehler), Zahlen endlich (Laufzeit, Kupons,
            Basis > 0), eine Spalte als Zinsangabe numerisch, ``None`` als Zins fehlt.

    Returns:
        Numerischer Indexvektor (Niveau, Länge ``nrow(data)``).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["estr"] = 3.0
        mm = simlev.index_money_market(d, "estr", spread=0.1)
        print(mm[-1])
    """
    fn = "index_money_market"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, fn)
    if _o is not None:
        return _sl_zurueck(index_money_market(data, rate, spread=spread, basis=basis, start=start), _o)
    _idx_data(data, fn)
    _idx_rate(rate, data, fn, "rate")
    spread = chk_num1(spread, fn, "spread")
    basis = chk_num1(basis, fn, "basis", lo=0, lo_open=True)
    start = chk_num1(start, fn, "start", lo=0, lo_open=True)
    data = _as_frame(data)
    # seit 1.7.0 Lückenregel: Zins vor seinem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Index
    # ab der ersten Zeile mit Zins (davor NA)
    _step_start_warn(rate, data, fn, "rate", vorher=False)
    i = np.asarray(_resolve_series(rate, data, "rate", vorher=False), dtype=np.float64)
    d = _days(_to_date(_col(data, "date"), "data$date"))
    # seit 1.6.5: Zinsreihe ohne Lücken, Tagesfaktor > 0
    from ._kon_util import fmt_date
    raw = (np.asarray(_col(data, rate), dtype=np.float64) if isinstance(rate, str) and rate in list(data.columns)
           else np.asarray(i, dtype=np.float64))
    k0 = _erste(~np.isnan(i))
    k = np.flatnonzero(np.isnan(raw) & (np.arange(raw.size) >= (0 if k0 is None else k0)))
    if k.size:
        chk_stop("a.mm_luecke", fn, "rate", fmt_date(int(d[k[0]])))

    # seit 1.7.0 im Kern (sl_idx_money_market, core/slc_idx_idx.cpp)
    def rechne(z):
        o = np.empty(len(i[z]))
        bad = _ext.slc_idx_money_market(_f64(i[z]), _f64(d[z]), float(spread), float(basis), float(start), o)
        if bad:
            chk_stop("a.mm_faktor", fn, fmt_date(int(d[z][bad - 1])))
        return o
    return _idx_ab(len(i), k0, rechne)


def index_currency_hedged(data, local, domestic_rate, foreign_rate, *, cost=0, basis=360, start=None):
    """Währungsgesicherte Reihe: lokale Rendite plus Zinsdifferenz, minus Sicherungskosten.

    Näherung einer rollierend per Devisentermingeschäft gesicherten Anlage: Die Rendite in Lokalwährung plus die
    Zinsdifferenz zwischen Heimat- und Fremdwährung (gedeckte Zinsparität), abzüglich Sicherungskosten: r^h_t =
    r^lokal_t + (i^heim_{t-1} - i^fremd_{t-1})/100 · Δt/B - k/100 · Δt/365 mit Zinsen des Vortags und
    Kalendertagen Δt seit der Vorzeile. Effekte aus der Absicherung nur des Anfangswerts einer Rollperiode
    (Restrisiko auf Kursgewinne) sind nicht enthalten.

    Seit 1.6.5 muss ``date`` aufsteigend und ohne NA sein und ``local`` (nach dem Füllen) endliche Werte > 0
    haben (sonst Fehler); eine Stufentabelle als Zins, die erst nach dem ersten Datentag beginnt, ergibt einen
    Hinweis; davor ist der Index NA, er beginnt an der ersten Zeile mit Wert.

    Args:
        data: DataFrame mit Spalte ``date``.
        local: Kursreihe in Lokalwährung (Niveau): Spaltenname in ``data`` oder numerischer Vektor der Länge
            ``nrow(data)``; Lücken werden mit dem letzten Wert gefüllt.
        domestic_rate, foreign_rate: Zinsen der Heimat- bzw. Fremdwährung in Prozent p. a. (Spaltenname, Vektor,
            Skalar, ``data.frame(date, value)`` oder benannter Vektor mit Datumsnamen).
        cost: Sicherungskosten in Prozent p. a. (Standard 0; Tagesbasis 365).
        basis: Tagesbasis der Zinsdifferenz (Standard 360).
        start: Startwert; ``None`` (Standard) = erster Wert der lokalen Reihe; sonst > 0. Seit 1.6.4 geprüft:
            ``local`` als Vektor mit der Länge ``nrow(data)``, ``cost`` endlich, ``basis`` > 0.

    Returns:
        Numerischer Indexvektor (Niveau, Länge ``nrow(data)``).

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["sp500"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        h = simlev.index_currency_hedged(d, "sp500", 3, 5, cost=0.1)
        print(d["sp500"].iloc[-1], h[-1])
    """
    fn = "index_currency_hedged"
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, fn)
    if _o is not None:
        return _sl_zurueck(index_currency_hedged(data, local, domestic_rate, foreign_rate, cost=cost, basis=basis, start=start), _o)
    _idx_data(data, fn)
    if local is None:
        chk_stop("fehlt", fn, "local")
    # local: Spaltenname einer numerischen Spalte oder numerischer Vektor der Länge nrow(data)
    if isinstance(chk_scalar(local), str):
        local = chk_name1(local, fn, "local")
        chk_cols(data, [local], fn)
        _idx_numcol(data, local, fn)
    else:
        if chk_is_factor(local):
            chk_stop("faktor", fn, "local")
        if (isinstance(local, np.ndarray) and local.ndim > 1) or isinstance(local, (pd.DataFrame, dict)):
            chk_stop("zahlen", fn, "local")
        chk_numvec(local, fn, "local")
        chk_len(np.atleast_1d(np.asarray(local, dtype=object)), len(data), fn, "local")
    _idx_rate(domestic_rate, data, fn, "domestic_rate")
    _idx_rate(foreign_rate, data, fn, "foreign_rate")
    cost = chk_num1(cost, fn, "cost")
    basis = chk_num1(basis, fn, "basis", lo=0, lo_open=True)
    start = chk_num1(start, fn, "start", lo=0, lo_open=True, null_ok=True)
    data = _as_frame(data)
    x = _as_numeric(_col(data, local)) if isinstance(local, str) else _as_numeric(local)
    x = _fill_na(x, "locf", keep_leading=True)   # seit 1.7.0 ohne Rückwärtsfüllen
    # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still -Inf bzw. sinnlose Werte)
    with np.errstate(invalid="ignore"):
        bad = np.flatnonzero(~np.isnan(x) & (np.isinf(x) | (x <= 0)))
    if bad.size:
        chk_stop("a.werte_positiv", fn, "local", int(bad[0]) + 1)
    # seit 1.7.0 Lückenregel: Zinsen vor ihrem ersten Datum bzw. Wert NA (bis 1.6.6 der erste Wert, mit Warnung); Reihe
    # ab der ersten Zeile mit Kurs und beiden Zinsen (davor NA)
    _step_start_warn(domestic_rate, data, fn, "domestic_rate", vorher=False)
    _step_start_warn(foreign_rate, data, fn, "foreign_rate", vorher=False)
    i_d = np.asarray(_resolve_series(domestic_rate, data, "domestic_rate", vorher=False), dtype=np.float64)
    i_f = np.asarray(_resolve_series(foreign_rate, data, "foreign_rate", vorher=False), dtype=np.float64)
    d = _days(_to_date(_col(data, "date"), "data$date"))
    x = np.asarray(x, dtype=np.float64)

    # seit 1.7.0 im Kern (sl_idx_hedged, core/slc_idx_idx.cpp); start None = erster Kurs
    def rechne(z):
        o = np.empty(len(x[z]))
        _ext.slc_idx_hedged(_f64(x[z]), _f64(i_d[z]), _f64(i_f[z]), _f64(d[z]), float(cost), float(basis),
                            None if start is None else float(start), o)
        return o
    return _idx_ab(len(x), _erste(~np.isnan(x) & ~np.isnan(i_d) & ~np.isnan(i_f)), rechne)


quiet_fp(globals(), ["index_bond", "index_money_market", "index_currency_hedged"])

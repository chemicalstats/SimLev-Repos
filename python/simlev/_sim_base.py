"""Grundfunktionen der Engine: Ausgabe- und Datumshilfen, Spaltendaten, Gebühren, Termine, Tarifweg (Prüfung,
``_TariffEnv``) und Kennzahlen (nachgebildet aus ``r/R/sim_base.R``; Julia: ``sim_simulation.jl``). Die Handels- und
Steuerfunktionen der Tagesschleife rechnet der gemeinsame C++-Kern (``_sim_engine.py``).
"""
from __future__ import annotations

import datetime as _dt
import functools
import math
import re
import sys
import threading
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from typing import Any, Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._iau_dates import days_from_civil
from ._sim_dates import from_days
from ._meldungen import EVAL_WARN as _MELD_EVAL_WARN
from ._r.rformat import _is_num, r_as_character, r_sprintf  # noqa: F401 (_is_num auch für Nachbarmodule)
from ._por_util import _match_arg
from ._sim_tax_tariff import SimLevTaxTariff
from ._r.rnum import NA_REAL as NA  # fehlender Wert (nan)
from ._ipr_pruefen import chk_msg   # seit 1.6.6

__all__ = ["calculate_dates_flags"]


# ═══════════════════════════════════════════════════════════════════════════
# Ausgabe und Hilfen
# ═══════════════════════════════════════════════════════════════════════════

def _cat(text: str) -> None:
    """``cat()``: Ausgabe auf stdout (details-Protokoll)."""
    sys.stdout.write(text)


def _message(text: str) -> None:
    """``message()``: Hinweis auf stderr (seit 1.6.6 über ``_kon_util._message``, in Studien gesammelt)."""
    from ._kon_util import _message as m
    m(text)


def _warn(text: str) -> None:
    """``warning()``: Python-Warnung mit dem deutschen Text aus R."""
    _sw.warn(text, UserWarning, stacklevel=3)


def _stop(text: str):
    """``stop()``: Fehler mit dem deutschen Text aus R."""
    raise ValueError(text)


def _sp(fmt: str, *args) -> str:
    return r_sprintf(fmt, *args)


def _eng_rv(art: int, x, par, nout: int) -> np.ndarray:
    """Übrige Rechnungen der Engine-Schicht im Kern (seit 1.7.0, research_vec op 64; Arten in
    ``core/slk_por_research.h``): 0 Zahlen des Steuerberichts, 1 ``summary``, 2 offene Lots."""
    from ._dsh_signals_core import research_vec
    return research_vec(64, np.asarray(x, dtype=np.float64).ravel(), [float(art)] + [float(p) for p in par], int(nout))


def _isna(x: Any) -> bool:
    if x is None:
        return True
    if isinstance(x, (float, np.floating)) and math.isnan(x):
        return True
    try:
        return x is pd.NA or x is pd.NaT
    except Exception:  # noqa: BLE001
        return False


def _is_bool(x: Any) -> bool:
    return isinstance(x, (bool, np.bool_))


def _is_true(x: Any) -> bool:
    """R ``isTRUE()``: nur ein echtes logisches TRUE zählt."""
    return isinstance(x, (bool, np.bool_)) and bool(x)


def _num_vec(x: Any) -> list | None:
    """Zahlenvektor aus Skalar/Folge (None, wenn nicht numerisch)."""
    if _is_num(x):
        return [float(x)]
    if isinstance(x, (list, tuple, np.ndarray, pd.Series)):
        vals = list(np.asarray(x, dtype=object).ravel())
        if all(_is_num(v) or v is None for v in vals):
            return [NA if v is None else float(v) for v in vals]
    return None


class _Default:
    """Standardwert eines Arguments (zeigt an, dass das Argument nicht angegeben wurde)."""

    __slots__ = ("value",)

    def __init__(self, value: Any):
        self.value = value

    def __repr__(self) -> str:
        return repr(self.value)


def _unwrap(x: Any) -> Any:
    return x.value if isinstance(x, _Default) else x


# ═══════════════════════════════════════════════════════════════════════════
# Datumswerte
# ═══════════════════════════════════════════════════════════════════════════

def _r_strptime_ymd(s: str) -> int | None:
    """``as.Date(s, format = "%Y-%m-%d")`` wie R's strptime (Ziffernfelder, Rest ignoriert; Kern
    core/slc_gka_rbase_date.cpp)."""
    return _ext.slc_r_strptime_ymd(s, "-")


def _as_date(x: Any) -> int | None:
    """``as.Date(x)`` für einen Wert (Text JJJJ-MM-TT bzw. JJJJ/MM/TT, Datum, Zahl); None = NA."""
    if x is None:
        return None
    if isinstance(x, (list, tuple, np.ndarray)) and not isinstance(x, str):
        vals = list(x)
        if len(vals) != 1:
            return None
        x = vals[0]
    if isinstance(x, str):
        z = _r_strptime_ymd(x)
        if z is None:
            z = _r_strptime_ymd(x.replace("/", "-", 2)) if re.match(r"^\s*\d{1,4}/\d{1,2}/\d", x) else None
        return z
    if isinstance(x, np.datetime64):
        if np.isnat(x):
            return None
        return int(x.astype("datetime64[D]").astype(np.int64))
    if isinstance(x, pd.Timestamp):
        if x is pd.NaT:
            return None
        if x.tzinfo is not None:
            x = x.tz_localize(None)
        return x.to_pydatetime().date().toordinal() - _dt.date(1970, 1, 1).toordinal()
    if isinstance(x, _dt.datetime):
        return x.date().toordinal() - _dt.date(1970, 1, 1).toordinal()
    if isinstance(x, _dt.date):
        return x.toordinal() - _dt.date(1970, 1, 1).toordinal()
    if _is_num(x):
        if math.isnan(float(x)):
            return None
        return int(math.floor(float(x)))
    return None


def _date_or_fail(x: Any) -> int:
    z = _as_date(x)
    if z is None:
        raise ValueError("character string is not in a standard unambiguous format")
    return z


# ═══════════════════════════════════════════════════════════════════════════
# Spaltenorientierte Daten (data.frame)
# ═══════════════════════════════════════════════════════════════════════════

class _Frame:
    """Spaltenorientierte Sicht auf ``data`` mit R-Spaltenarten.

    Arten: ``numeric`` (float64, NaN = NA), ``logical`` (object: True/False/None),
    ``character`` (object: str/None), ``factor`` (object: str/None), ``date`` (Tage seit
    1970-01-01 als float, NaN = NA), ``posixct`` (wie date, aus Datum-Uhrzeit), ``other``.
    """

    def __init__(self, names: list, cols: dict, kinds: dict, filled_attr: Any = None):
        self.names = names
        self.cols = cols
        self.kinds = kinds
        self.filled_attr = filled_attr

    @property
    def nrow(self) -> int:
        return len(self.cols[self.names[0]]) if self.names else 0

    def __contains__(self, name: Any) -> bool:
        return isinstance(name, str) and name in self.cols

    def get(self, name: str):
        return self.cols.get(name)

    def set(self, name: str, arr, kind: str) -> None:
        if name not in self.cols:
            self.names.append(name)
        self.cols[name] = arr
        self.kinds[name] = kind

    def drop(self, name: str) -> None:
        if name in self.cols:
            self.names.remove(name)
            del self.cols[name]
            del self.kinds[name]

    def copy(self) -> "_Frame":
        """Kopie mit eigenen Spalten (Fonds-Wrapper: normalisierte Daten für die innere Rechnung)."""
        return _Frame(list(self.names), {nm: np.copy(self.cols[nm]) for nm in self.names}, dict(self.kinds),
                      self.filled_attr)

    def take(self, idx: np.ndarray) -> None:
        for nm in self.names:
            self.cols[nm] = self.cols[nm][idx]

    def is_numeric(self, name: str) -> bool:
        return self.kinds.get(name) == "numeric"

    def r_class(self, name: str) -> str:
        return {"numeric": "numeric", "logical": "logical", "character": "character", "factor": "factor",
                "date": "Date", "posixct": "POSIXct"}.get(self.kinds.get(name), "list")


class _StudyCache:
    """Prüf-Cache je Studie (seit 1.5.1; R ``.sim_study_env``): Studien (``bootstrap_study``, ``param_search``,
    ``sensitivity_*``, ``planning_lumpsum_vs_dca``) rufen ``simulation()`` vielfach mit denselben Daten auf. Solange
    eine Studie läuft, merkt sich ``simulation()`` je Art den zuletzt gesehenen Schlüssel und das Ergebnis von
    Umwandlungen und Prüfungen, die ohne Meldung durchgingen (Datumsspalte, eindeutige Tage); Meldungen und
    Warnungen entstehen weiter je Lauf, Fehler brechen vor dem Merken ab. Außerhalb einer Studie wirkungslos."""
    on = False
    m: dict = {}
    # Studienkern (seit 1.6.5; _sim_prepared.py): Vorlagen, einmal gesehene und nie gemerkte Schlüssel,
    # Merker "nächster Lauf wird Vorlage" und die gemerkte Vorlage
    prep: list = []
    seen: list = []
    never: list = []
    cap = False
    cap_out = None


def _sim_study() -> bool:
    if _StudyCache.on:
        return False
    _StudyCache.on = True
    _StudyCache.m = {}
    _StudyCache.prep, _StudyCache.seen, _StudyCache.never = [], [], []
    return True


def _sim_study_end(own: bool) -> None:
    if own:
        _StudyCache.on = False
        _StudyCache.m = {}
        _StudyCache.prep, _StudyCache.seen, _StudyCache.never = [], [], []
        _StudyCache.cap, _StudyCache.cap_out = False, None


def _study_scope(f):
    """Dekorator der Studien: Prüf-Cache für die Dauer des Aufrufs (geschachtelte Studien teilen ihn)."""
    @functools.wraps(f)
    def wrapper(*args, **kwargs):
        own = _sim_study()
        try:
            return f(*args, **kwargs)
        finally:
            _sim_study_end(own)
    return wrapper


def _memo_arr(what: str, key: np.ndarray):
    """Eintrag ``what`` des Prüf-Caches, wenn sein Schlüssel gleich ``key`` ist (Typ, Form, Werte), sonst None."""
    if not _StudyCache.on:
        return None
    e = _StudyCache.m.get(what)
    if e is None:
        return None
    k = e[0]
    if k.dtype != key.dtype or k.shape != key.shape or not np.array_equal(k, key):
        return None
    return e[1]


def _memo_set(what: str, key: np.ndarray, val: Any) -> None:
    if _StudyCache.on:
        _StudyCache.m[what] = (np.array(key, copy=True), val)


def _memo_slice(what: str, key: np.ndarray):
    """Anfang ``i``, wenn ``key`` ein zusammenhängender Ausschnitt des Schlüssels von ``what`` ist (Studien über
    Zeitfenster derselben Daten, planning_lumpsum_vs_dca), sonst None."""
    if not _StudyCache.on or key.size == 0:
        return None
    e = _StudyCache.m.get(what)
    if e is None:
        return None
    k = e[0]
    if k.dtype != key.dtype or k.ndim != 1 or key.ndim != 1 or key.size > k.size:
        return None
    for i in np.flatnonzero(k[:k.size - key.size + 1] == key[0])[:1]:
        if np.array_equal(k[i:i + key.size], key):
            return int(i)
    return None


def _filled_matrix(fa: Any) -> tuple[np.ndarray | None, list | None, int]:
    """Attribut ``filled``: (Matrix, Spaltennamen, Zeilenzahl); Vektor: Matrix None."""
    if fa is None:
        return None, None, 0
    if isinstance(fa, pd.DataFrame):
        return np.asarray(fa.to_numpy(), dtype=bool), [str(c) for c in fa.columns], len(fa)
    if isinstance(fa, Mapping):
        keys = list(fa.keys())
        m = np.column_stack([np.asarray(fa[k], dtype=bool) for k in keys]) if keys else np.zeros((0, 0), bool)
        return m, [str(k) for k in keys], m.shape[0]
    a = np.asarray(fa)
    if a.ndim == 2:
        return a.astype(bool), None, a.shape[0]
    return None, None, a.size


# ═══════════════════════════════════════════════════════════════════════════
# Gebühren (R: .fee_env, .fee_spec, .fee_amount, .fee_volume)
# ═══════════════════════════════════════════════════════════════════════════

class _FeeEnv(threading.local):
    """Paket-Umgebung ``.fee_env``: Summe der gezahlten Gebühren (die Gebühren je Order rechnet der Kern). Seit 1.7.0
    je Thread (``threading.local``): gleichzeitige Läufe in Threads (``cores > 1``) schreiben nicht mehr in eine
    gemeinsame Summe (bis 1.6.6 bekamen Läufe dort das ``fees_paid`` eines anderen Laufs)."""

    def __init__(self):
        self.paid = 0.0


_FEE = _FeeEnv()


def _fee_spec(x: Any, fn: str, arg: str) -> dict | None:
    """Gebührenangabe normalisieren (R ``.fee_spec``); ``fn``/``arg`` für Meldungen (seit 1.6.4; bis dahin
    "order_fee/dca_fee" bzw. ganz ohne Funktionsnamen)."""
    from ._ipr_pruefen import _to_float, chk_scalar, chk_stop
    if x is None:
        return None
    if isinstance(x, (list, tuple, np.ndarray, pd.Series)) and _is_num(chk_scalar(x)):   # Länge 1 wie Einzelwert
        x = chk_scalar(x)
    if _is_num(x):
        x = {"fixed": _to_float(x)}   # 10**400 ergibt inf (Meldung wie R) statt OverflowError
    if not isinstance(x, Mapping):
        chk_stop("ut1.gebuehr", fn, arg)
    names = [str(k) for k in x.keys()]
    # Tippfehler nicht still ignorieren; je Fall eine Meldung aus der Tabelle
    if len(x) and any(k == "" for k in names):
        chk_stop("e2.benannt", fn, arg)
    unk = [k for k in names if k not in ("fixed", "percent", "min", "max")]
    if unk:
        chk_stop("ut1.gebuehr_feld", fn, unk[0], arg)
    # seit 1.6.4: je Feld eine einzelne Zahl, nicht NA, endlich (max auch Inf); bis 1.6.3 rechnete Python
    # mit Text wie mit der Zahl. Negative Werte und min > max meldet die Prüfung danach.
    vals = {}
    for k in names:
        v = chk_scalar(x[k])
        if v is None:
            continue
        if not (_is_num(v) and not math.isnan(_to_float(v))
                and (math.isfinite(_to_float(v)) or (k == "max" and _to_float(v) == math.inf))):
            chk_stop("e1.zahl_inf" if k == "max" else "zahl", fn, "%s$%s" % (arg, k))
        vals[k] = v

    def g(k, dflt):
        v = vals.get(k)
        return dflt if v is None else _to_float(v)
    s = {"fixed": g("fixed", 0.0), "percent": g("percent", 0.0) / 100, "min": g("min", 0.0), "max": g("max", math.inf)}
    if s["fixed"] < 0 or s["percent"] < 0 or s["min"] < 0 or s["max"] < s["min"]:
        chk_stop("ut1.gebuehr_negativ", fn, arg)
    if s["fixed"] == 0 and s["percent"] == 0 and s["min"] == 0:
        return None
    return s


# ═══════════════════════════════════════════════════════════════════════════
# Termine und Flags
# ═══════════════════════════════════════════════════════════════════════════

def _sched_spec(mode, span, unit, days, dates: np.ndarray, value, anchor, start_date, skip_start) -> tuple:
    """Angaben eines Terminplans für den Kern (core/slk_sim_prepare.h): (si, start, days, dcode)
    wie ``.sched_spec`` in R; den Schritt liest R aus ``"<span> months"`` (``as.integer``), den Tag von ``days`` für
    anchor = "start" aus ``as.Date("2000-1-<days>")`` (0 = NA)."""
    if not mode or unit is None or (value is not None and value <= 0):
        return np.zeros(7, dtype=np.int32), 0.0, None, None
    if span is None:
        span = 1
    unit = _match_arg(unit, ("month", "quarter", "year"), "unit")
    anchor = _match_arg(anchor, ("start", "end"), "anchor")
    dmax = int(dates.max())
    start = int(dates.min()) if start_date is None else _date_or_fail(start_date)
    step = int(float(r_as_character(span * 3 if unit == "quarter" else span)))
    sd, td = from_days(start), from_days(dmax)
    first = days_from_civil(sd.year, 1 if unit == "year" else sd.month, 1)
    on = 1
    if step < 1 or first > dmax:   # wie seq(): Fehler, sonst hoechstens first (= letzter Tag)
        same = (sd.year, 1 if unit == "year" else sd.month) == (td.year, 1 if unit == "year" else td.month)
        if not same:
            _stop("invalid '(to - from)/by'" if step == 0 else "wrong sign in 'by' argument")
        on, step = int(first == dmax), 1
    dd = dcode = None
    if days is not None:
        dd = np.ascontiguousarray(np.atleast_1d(np.asarray(days, dtype=np.float64)))
        dcode = np.array([0 if (z := _r_strptime_ymd("2000-1-" + r_as_character(v))) is None else z - 10956
                          for v in dd], dtype=np.int32)
    si = np.array([on, unit == "year", unit == "quarter", anchor == "end", bool(skip_start), days is not None,
                   min(step, 2 ** 31 - 1)], dtype=np.int32)
    return si, float(start), dd, dcode


def _calculate_dates_flags(mode, span, unit, days, dates: np.ndarray, value, anchor, start_date,
                           skip_start, liquidate) -> np.ndarray:
    si, start, dd, dcode = _sched_spec(mode, span, unit, days, dates, value, anchor, start_date, skip_start)
    out = _ext.sim_dates_flags(np.ascontiguousarray(dates, dtype=np.float64), si, start, dd, dcode,
                               int(bool(si[0]) and bool(liquidate)))
    return np.frombuffer(out, dtype=np.int32).astype(bool)


def _check_taxable_income(x: Any, years: list[int], who: str = "simulation", plan_ok: bool = False) -> dict:
    """zvE prüfen (R: ``.check_taxable_income``). ``plan_ok`` (``income_tariff()``): ein Vektor ohne Namen
    (ein Wert je Planjahr von ``withdrawal_simulation()``) ist zulässig; Ergebnis dann mit ``plan`` (Werte)."""
    form = ("eine Zahl (zvE in EUR f\u00fcr alle Jahre), ein nach Kalenderjahren benannter Zahlenvektor "
            "(z. B. c(\"2024\" = 50000, \"2025\" = 52000)) oder ein data.frame mit den Spalten year und taxable_income")
    names: list | None = None
    vals: list | None = None
    if isinstance(x, pd.DataFrame):
        nm = [str(c).lower() for c in x.columns]
        yc = next((nm.index(c) for c in ("year", "jahr") if c in nm), None)
        vc = next((nm.index(c) for c in ("taxable_income", "betrag", "amount", "zve") if c in nm), None)
        if yc is None or vc is None:
            if x.shape[1] != 2:
                _stop(chk_msg("a.m_check_taxable_income", who, ", ".join(str(c) for c in x.columns)))
            yc, vc = 0, 1
        for j in (yc, vc):   # bis 1.6.3 Jahr still als Text
            if isinstance(x.iloc[:, j].dtype, pd.CategoricalDtype):
                from ._ipr_pruefen import chk_stop
                chk_stop("spalte_faktor", who, str(x.columns[j]))
        kind, col = _column(x.iloc[:, vc])
        if kind != "numeric":
            _stop(chk_msg("a.m_check_taxable_income_2", who, x.columns[vc]))
        vals = [float(v) for v in col]
        # seit 1.6.5: fehlendes Jahr mit eigener Meldung, in allen drei Sprachen gleich
        ycol = list(x.iloc[:, yc])
        for i, v in enumerate(ycol):
            if v is None or v is pd.NA or v is pd.NaT or (isinstance(v, float) and math.isnan(v)):
                from ._ipr_pruefen import chk_stop
                chk_stop("a.zve_jahr_na", who, i + 1, str(x.columns[yc]))
        names = [r_as_character(v) if _is_num(v) else str(v) for v in ycol]
    elif isinstance(x, pd.Series):
        kind, col = _column(x)
        if kind != "numeric":
            vals = None
        else:
            vals = [float(v) for v in col]
            # seit 1.6.5: nur der Standardindex 0, 1, 2, ... gilt als "ohne Namen";
            # jeder andere Index (auch range(2024, 2027)) sind Kalenderjahre wie in R
            idx = x.index
            if not (isinstance(idx, pd.RangeIndex) and idx.start == 0 and idx.step == 1):
                names = [r_as_character(v) if _is_num(v) else str(v) for v in idx]
    elif isinstance(x, Mapping):
        if all(_is_num(v) for v in x.values()) and len(x):
            vals = [float(v) for v in x.values()]
            names = [r_as_character(k) if _is_num(k) else str(k) for k in x.keys()]
    else:
        vals = _num_vec(x)
    if vals is not None and len(vals) == 0:   # seit 1.6.4 auch eine leere Tabelle (wie R)
        vals = None
    if vals is None or (isinstance(x, np.ndarray) and x.ndim > 1):
        _stop(chk_msg("a.m_check_taxable_income_3", who, form))   # seit 1.6.4 ohne Eingabewert
    for i, v in enumerate(vals):
        if not math.isfinite(v):
            _stop(chk_msg("a.m_check_taxable_income_4", who, (" (f\u00fcr %s)" % names[i]) if names is not None else ""))
    if len(vals) == 1 and names is None:
        return {"all": vals[0], "by_year": None}
    if plan_ok and names is None:
        return {"all": None, "by_year": None, "plan": vals}
    if names is None or any(nm is None or nm == "" for nm in names):
        _stop(chk_msg("m.check_taxable_income", who, len(vals), form, " (ein Vektor ohne Namen, ein Wert je Planjahr, gilt nur in withdrawal_simulation())"
                 if names is None else ""))
    yy = []
    for nm in names:
        # wie R as.integer(trimws(nm)) und as.character(yy) == trimws(nm): nur ASCII-Leerraum abschneiden, Ziffern 0-9,
        # Ganzzahl im R-Bereich (seit 1.6.4; bis 1.6.3 Unicode-Leerraum und Jahre wie 3000000000 angenommen)
        t = nm.strip(" \t\r\n")
        y = int(t) if re.fullmatch(r"-?[0-9]+", t) else None
        if y is not None and abs(y) > 2147483647:
            y = None
        if y is None or str(y) != t:
            _stop(chk_msg("a.m_check_taxable_income_5", who, nm))
        yy.append(y)
    for i, y in enumerate(yy):
        if y in yy[:i]:
            _stop(chk_msg("m.check_taxable_income_2", who, y))
    miss = [y for y in years if y not in yy]
    if miss:
        _stop(chk_msg("m.check_taxable_income_3", who, "Simulationsjahr" if len(miss) == 1 else "Simulationsjahre", ", ".join(str(m) for m in miss), ", ".join(str(y) for y in sorted(yy)), min(years), max(years)))
    return {"all": None, "by_year": {str(y): v for y, v in zip(yy, vals)}}


class _TariffEnv:
    """Umgebung der Tarifrechnung (R: ``tariff_env``)."""

    def __init__(self):
        self.tariff: SimLevTaxTariff | None = None
        self.zve_all: float | None = None
        self.zve: dict | None = None
        self.ks: dict = {}
        self.church_k = 0.0
        self.use_gp = False
        self.rows: list = []


# ═══════════════════════════════════════════════════════════════════════════
# Kennzahlen
# ═══════════════════════════════════════════════════════════════════════════

# Warnungen von uniroot (Codes 1-3 der Auswertung, core/meldungen.tsv)
_XIRR_WARN = {k: _MELD_EVAL_WARN[str(k)] for k in (1, 2, 3)}


def _xirr_rate(t: np.ndarray, amount: np.ndarray, end_value: float, horizon: float) -> float:
    """``.xirr_rate()``: interner Zinsfuß p. a. (Brent über u = T log(1 + r)); im Kern
    (``core/slk_sim_evaluate.h``, ``_ext.sim_xirr``), Warnungen von ``uniroot`` mit den Texten von R."""
    v, msgs = _ext.sim_xirr(np.ascontiguousarray(t, dtype=np.float64), np.ascontiguousarray(amount, dtype=np.float64),
                            float(end_value), float(horizon))
    for m in msgs:
        _warn(_XIRR_WARN[m[0]])
    return v


def _skew_kurt(x: np.ndarray, na_rm: bool, excess: bool) -> np.ndarray:
    """Schiefe und Kurtosis im Kern (seit 1.7.0: research_vec op 38, ``sl_num_moments`` in core/slc_gnu_num.h, dieselbe
    Rechnung wie die Auswertung von simulation() und result_analysis(), seit 1.7.0 auch deren Rauschschwelle: eine
    Streuung im Rundungsrauschen gilt als 0); out: Schiefe, Kurtosis, je 1 = NA."""
    out = np.empty(4)
    _ext.research_vec(38, np.ascontiguousarray(x, dtype=np.float64),
                      np.array([1.0 if na_rm else 0.0, 1.0 if excess else 0.0, 1.0]), out)
    return out


def calculate_dates_flags(mode, span, unit, days, dates, value=None, anchor=("start", "end"), start_date=None,
                          skip_start=False, liquidate=False) -> np.ndarray:
    """``calculate_dates_flags()``: logischer Vektor der Termine (Sparplan, Rebalancing) zu ``dates``.

    ``dates`` als Tage seit 1970-01-01 (ganzzahlig) oder ``datetime64``.
    """
    d = np.asarray(dates)
    if np.issubdtype(d.dtype, np.datetime64):
        d = d.astype("datetime64[D]").astype(np.int64)
    return _calculate_dates_flags(mode, span, unit, days, d.astype(np.int64), value, anchor, start_date,
                                  skip_start, liquidate)


# R rechnet mit NA (signalisierendes NaN) ohne Gleitkomma-Warnungen; numpy meldete sonst
# "invalid value encountered" bei jeder Rechnung mit NA.
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["calculate_dates_flags"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._kon_sim_base import _column  # noqa: E402

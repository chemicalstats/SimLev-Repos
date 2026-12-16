"""Fonds-Wrapper (Gegenstück zu ``r/R/sim_wrapper.R``): Anteilswert (NAV) aus einer inneren Strategie.

Diese Datei enthält:
  _MsgPrefix()
  _Tee()
  _nav_same()
  _nav_key()
  _NoSnap()  Ein Baustein lässt sich nicht sicher abbilden (dann kein Cache).
  _nav_snap()
  _frame_rows()  Zeilen ``i0:`` von ``fr`` (ohne Attribut ``filled``).
  _wrapper_nav_calc()
  _nav_raw()
"""
from __future__ import annotations

import contextlib
import io
import sys
import warnings
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from typing import Any, Mapping

import numpy as np
import pandas as pd

from ._sim_dates import fmt_date
from . import _sim_dependence_core as _dcore
from ._r.rformat import r_format1
from ._sim_base import _FEE, _Frame, _StudyCache, _filled_matrix, _isna
from ._sim_blocks import SimLevSplitRule, sim_costs
from ._sim_config import _strategy_columns
from ._sim_data_prep import _days_to_civil
from ._stu_util import _cond_msg
from ._ipr_pruefen import chk_msg, chk_stop


class _MsgPrefix(io.TextIOBase):
    """Meldungen der inneren Rechnung mit Präfix weitergeben (R: ``withCallingHandlers(message = )``): eine
    Meldung endet mit einem Zeilenumbruch; ``"Hinweis: "`` am Anfang wird durch das Präfix ersetzt."""

    def __init__(self, target, tag: str):
        super().__init__()
        self._t = target
        self._tag = tag
        self._buf = ""

    def writable(self) -> bool:
        return True

    def write(self, s: str) -> int:
        self._buf += s
        if self._buf.endswith("\n"):
            self._emit()
        return len(s)

    def _emit(self) -> None:
        m, self._buf = self._buf, ""
        if m.startswith("Hinweis: "):
            m = m[len("Hinweis: "):]
        self._t.write("Hinweis: %s (innere Rechnung): %s" % (self._tag, m))

    def flush(self) -> None:
        if self._buf:
            self._emit()
        self._t.flush()


class _Tee(io.TextIOBase):
    """Strom weitergeben und mitschreiben (Wiederholung der Meldungen eines gemerkten Anteilswerts)."""

    def __init__(self, target):
        super().__init__()
        self._t = target
        self.text = []

    def writable(self) -> bool:
        return True

    def write(self, s: str) -> int:
        self.text.append(s)
        return self._t.write(s)

    def flush(self) -> None:
        self._t.flush()


def _nav_same(a, b) -> bool:
    """Gleichheit zweier Schlüsselteile des Anteilswert-Caches: Felder Bit für Bit (object-Felder nur mit
    identischen Elementen oder gleichen Zeichenketten), sonst ``==`` bzw. Identität für Objekte."""
    if isinstance(a, np.ndarray) or isinstance(b, np.ndarray):
        if not (isinstance(a, np.ndarray) and isinstance(b, np.ndarray)) or a.dtype != b.dtype or a.shape != b.shape:
            return False
        if a.dtype.kind in "fiub":
            return a.tobytes() == b.tobytes()
        if a.dtype == object:
            return all(x is y or (type(x) is str and type(y) is str and x == y)
                       for x, y in zip(a.ravel().tolist(), b.ravel().tolist()))
        return False
    if isinstance(a, tuple) and isinstance(b, tuple):
        return len(a) == len(b) and all(_nav_same(x, y) for x, y in zip(a, b))
    return type(a) is type(b) and a == b


def _nav_key(d: _Frame, wrapper, splits, tag: str, who: str):
    """Schlüssel der inneren Rechnung von ``_wrapper_nav_calc`` in einer Studie (seit 1.6.3, Teil B B15): Daten
    (Spalten Bit für Bit, Arten, Attribut ``filled``), Wrapper und seine Bausteine (Identität), Splits (Schwellen),
    Kennungen der Meldungen. ``None``, wenn eine Eingabe sich nicht sicher vergleichen lässt (dann kein Cache)."""
    fa = d.filled_attr
    if fa is None:
        fk = None
    elif isinstance(fa, pd.DataFrame) and all(dt == np.bool_ for dt in fa.dtypes):
        fk = (tuple(str(c) for c in fa.columns), np.ascontiguousarray(fa.to_numpy(dtype=bool)))
    else:
        return None
    if splits is None:
        sk = None
    elif isinstance(splits, SimLevSplitRule) and list(splits.keys()) == ["thresh"]:
        sk = ("thresh", np.array(np.asarray(splits["thresh"], dtype=np.float64), copy=True))
    else:
        return None
    if any(d.kinds[nm] not in ("numeric", "date", "logical", "character", "factor") for nm in d.names):
        return None
    objs = (wrapper, wrapper["strategy"], wrapper["rebalance"], wrapper["order_fee"], wrapper["volume"])
    # seit 1.6.5: Abzug des Inhalts statt der Identität (id) der Bausteine; ein an Ort und Stelle geänderter
    # Wrapper lieferte sonst in einer Studie den alten Anteilswert
    try:
        snap = tuple(_nav_snap(o) for o in objs[1:]) + (_nav_snap({k: v for k, v in wrapper.items() if k != "strategy"}),)
    except _NoSnap:
        return None
    return (tag, who, snap, sk, tuple(d.names), tuple(d.kinds[nm] for nm in d.names),
            tuple(np.copy(d.cols[nm]) for nm in d.names), fk), objs


class _NoSnap(Exception):
    """Ein Baustein lässt sich nicht sicher abbilden (dann kein Cache)."""


def _nav_snap(o):
    """Abzug eines Bausteins für den Schlüssel des Anteilswert-Caches (seit 1.6.5): Zahlen, Texte, Daten
    und None unverändert, Felder als Kopie, Listen und Abbildungen (auch Strategie und Bausteine) als Tupel mit Typ und
    Schlüsseln; sonst :class:`_NoSnap`."""
    import datetime as _dt
    if o is None or isinstance(o, (bool, int, float, str, np.generic, _dt.date, np.datetime64)):
        return (type(o).__name__, o)
    if isinstance(o, np.ndarray):
        if o.dtype.kind not in "fiubM":
            raise _NoSnap
        return ("ndarray", np.array(o, copy=True))
    if isinstance(o, Mapping):
        return (type(o).__name__, tuple((str(k), _nav_snap(v)) for k, v in o.items()))
    if isinstance(o, (list, tuple)):
        return (type(o).__name__, tuple(_nav_snap(v) for v in o))
    raise _NoSnap


def _frame_rows(fr: _Frame, i0: int) -> _Frame:
    """Zeilen ``i0:`` von ``fr`` (ohne Attribut ``filled``)."""
    return _Frame(list(fr.names), {nm: fr.cols[nm][i0:].copy() for nm in fr.names}, dict(fr.kinds), None)


def _wrapper_nav_calc(data: _Frame, wrapper: SimLevWrapperConfig, splits: Any, tag: str, who: str) -> SimLevWrapperNav:
    """Anteilswert eines Wrappers rechnen (R: ``.wrapper_nav_calc``); Rechenregeln im Kopf der Datei.

    ``data``: Spaltendaten (``_Frame``) mit ``date`` (Tage, aufsteigend, ohne Doppelte) und den inneren
    Kursspalten; ``data.filled_attr`` geht an die innere Rechnung. ``splits``: ``None`` oder
    :class:`simlev.SimLevSplitRule` (für die inneren Spalten). ``tag``/``who``: Kennung für Meldungen bzw.
    Warnungen und Fehler.
    """
    from ._sim_simulation import simulation
    st = wrapper["strategy"]
    cols = _strategy_columns(st)
    miss = [c for c in cols if c not in data]
    if miss:
        raise ValueError(chk_msg("m.wrapper_nav_calc", who, "Kursspalte" if len(miss) == 1 else "Kursspalten", ", ".join("'%s'" % m for m in miss), "fehlt" if len(miss) == 1 else "fehlen", ", ".join(nm for nm in data.names if nm != "date")))
    n0 = data.nrow
    has = np.zeros(n0, dtype=bool)
    for cc in cols:
        col = data.get(cc)
        isna = np.isnan(col) if data.is_numeric(cc) else np.array([_isna(v) for v in col], dtype=bool)
        has |= ~isna
    if not has.any():
        raise ValueError(chk_msg("m.wrapper_nav_calc_2", who, ", ".join(cols)))
    r0 = int(np.flatnonzero(has)[0])
    d = data
    if r0 > 0:
        fa = data.filled_attr
        d = _frame_rows(data, r0)
        fa_m, fa_cols, fa_n = _filled_matrix(fa)
        if fa_m is not None and fa_n == n0:
            d.filled_attr = pd.DataFrame(fa_m[r0:, :], columns=fa_cols) if fa_cols is not None else fa_m[r0:, :]
    S = 100.0 if wrapper["volume"] is None else float(wrapper["volume"])

    # Paketzustand der Ordergebühren sichern; die innere Rechnung setzt ihn zurück
    # In einer Studie (sensitivity_*, param_search, bootstrap_study, …) merkt sich die Rechnung je Kennung die
    # letzte innere Rechnung ohne Fehler samt ihren Meldungen und Warnungen (seit 1.6.3); bei gleichem Schlüssel
    # (_nav_key) werden diese wiederholt statt neu gerechnet. Außerhalb einer Studie unverändert.
    kk = _nav_key(d, wrapper, splits, tag, who) if _StudyCache.on else None
    ent = _StudyCache.m.get("wrapper_nav:" + tag) if kk is not None else None
    err = None
    if ent is not None and _nav_same(ent[0], kk[0]):
        text, msgs, res = ent[1]
        if text:
            sys.stderr.write(text)
        sys.stderr.flush()
    else:
        fee_old = dict(vars(_FEE))
        tee = _Tee(sys.stderr) if kk is not None else None
        pre = _MsgPrefix(sys.stderr if tee is None else tee, tag)
        caught: list = []
        try:
            with warnings.catch_warnings(record=True) as wl:
                warnings.simplefilter("always")
                try:
                    with contextlib.redirect_stderr(pre):
                        res = simulation(d, st, start_value=S, costs=sim_costs(order_fee=wrapper["order_fee"]),
                                         rebalance=wrapper["rebalance"], splits=splits, tax=None, fractions=True)
                except Exception as e:  # noqa: BLE001 - R: tryCatch(error = )
                    err = e
                finally:
                    pre.flush()
                caught = list(wl)
        finally:
            vars(_FEE).clear()
            vars(_FEE).update(fee_old)
        msgs = [str(w.message) for w in caught]
        if kk is not None and err is None:
            _StudyCache.m["wrapper_nav:" + tag] = (kk[0], ("".join(tee.text), msgs, res), kk[1])
    for m in msgs:
        _sw.warn(chk_msg("m.wrapper_nav_calc_3", who, m), UserWarning, stacklevel=2)
    if err is not None:
        raise ValueError(chk_msg("m.wrapper_nav_calc_3", who, _cond_msg(err))) from err

    rdays = np.asarray(res["dates"]).astype("datetime64[D]").astype(np.int64)
    rfilled = np.asarray(res["filled"], dtype=bool)
    # Stelle jedes Tags in res["dates"] (aufsteigend, ohne Doppelte): seit 1.6.4 über np.searchsorted (gleiche
    # Stellen wie das Dict int(Tag) -> Stelle); fehlt ein Tag oder ist er keine endliche Zahl, wie bisher über das Dict
    dd = np.asarray(d.get("date"))
    idx = None
    if dd.ndim == 1 and dd.dtype.kind in "fi" and rdays.size and bool(np.all(rdays[1:] > rdays[:-1])):
        with np.errstate(invalid="ignore"):
            fin = bool(np.all(np.abs(dd) < 2.0 ** 62)) if dd.dtype.kind == "f" else True
        if fin:
            key = np.trunc(dd).astype(np.int64) if dd.dtype.kind == "f" else dd.astype(np.int64)
            pos_ = np.searchsorted(rdays, key)
            if bool(np.all(pos_ < rdays.size)) and bool(np.all(rdays[np.minimum(pos_, rdays.size - 1)] == key)):
                idx = pos_.astype(np.int64)
    if idx is None:
        pos = {int(z): i for i, z in enumerate(rdays)}
        idx = np.array([pos[int(z)] for z in d.get("date")], dtype=np.int64)
    idx = idx[~rfilled[idx]]
    if idx.size == 0:
        chk_stop("a.m_wrapper_nav_calc", who)
    day = rdays[idx]
    G = np.asarray(res["worth"], dtype=np.float64)[idx]
    yr = _days_to_civil(day)[0]                      # seit 1.5.1 vektorisiert statt year_of je Tag
    fee = float(wrapper["costs"]["fee"])
    pf = float(wrapper["costs"]["performance_fee"])
    # Tagesschleife im Kern (core/slk_sim_wrapper.h, wrapper_nav_core; bis 1.5.0 hier in Python)
    bad, nav, gross, fee_t, acc_t, paid_t, hwm = _dcore.wrapper_nav_core(G, day.astype(np.float64), yr, fee, pf, S,
                                                                         float(rdays[0]))
    if bad >= 0:
        G_prev = S if bad == 0 else float(G[bad - 1])
        chk_stop("a.m_wrapper_nav_calc_2", who, fmt_date(int(day[bad])), r_format1(float(G[bad])), r_format1(G_prev))
    out = SimLevWrapperNav({"date": day.astype("datetime64[D]"), "nav": nav, "gross": gross, "fee": fee_t,
                            "perf_fee": acc_t, "perf_paid": paid_t, "hwm": hwm})
    object.__setattr__(out, "_attrs", _NavAttrs(inner=res, wrapper=wrapper))   # Auswahl ohne attrs (_NavAttrs)
    object.__setattr__(out, "_nav_raw", (day.copy(), nav.copy()))   # für die Engine (ohne Kopie der attrs)
    return out


def _nav_raw(x: SimLevWrapperNav) -> tuple:
    """(Tage, Anteilswerte) eines Ergebnisses von ``_wrapper_nav_calc`` (Tage seit 1970 als int64)."""
    raw = getattr(x, "_nav_raw", None)
    if raw is not None:
        return raw
    return (np.asarray(x["date"]).astype("datetime64[D]").astype(np.int64), np.asarray(x["nav"], dtype=np.float64))


# R rechnet mit NA (signalisierendes NaN) ohne Gleitkomma-Warnungen
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_wrapper_nav_calc"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._wra_wrapper import SimLevWrapperConfig, _NavAttrs, SimLevWrapperNav  # noqa: E402

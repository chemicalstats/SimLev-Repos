"""Taktische Allokation über zeitvariable Zielgewichte (Gegenstück zu ``r/R/ind_tactical.R``).

- :func:`signal_state`            Kauf-/Verkaufssignale -> dauerhafter Zustand
- :func:`momentum_score`          Momentum-Score je Anlage

Diese Datei enthält:
  _as_int1()  ``as.integer(x)`` für einen Wert (NA bei Unlesbarem); Liste bei Länge != 1.
  _sig_part()
  _lgl()
  _e5_signal()
  _weights_ok()
  _rot_vol()
  _setdiff()
  _col()
  _num()
  _e5_sigvec_len()
  _tac_handel()
Hüllen im Modul simlev._ext: src/_ext_ind.cpp (slc_mom_score, slc_sig_state); Rechnung in slc_ind_prep.cpp,
  slc_ind_prep.h, slc_ind_sig.cpp (src/core/, Kopien von core/).
"""
from __future__ import annotations

import math
from . import _irn_warnung as _sw  # Warnungen bei jedem Aufruf (seit 1.7.0)
from collections.abc import Mapping

import numpy as np
import pandas as pd

from . import _ext
from ._gnu_util import _days
from ._kon_data_prep import _names as _df_names   # seit 1.6.4 eine Fassung
from ._ipr_pruefen import _e5_choice
from ._ind_data_prep import _e5_data_dates, _e5_lookbacks, _e5_numcols
from ._kon_data_prep import _e5_names
from ._ipr_pruefen import chk_bool1, chk_intvec, chk_max, chk_nofactor, chk_stop
from ._ipr_pruefen import chk_msg   # seit 1.6.6
from ._kon_util import _unique
from ._ipr_pruefen import chk_is_factor


__all__ = ["signal_state", "momentum_score"]


def _as_int1(x):
    """``as.integer(x)`` für einen Wert (NA bei Unlesbarem); Liste bei Länge != 1."""
    vals = [x] if np.ndim(x) == 0 or isinstance(x, str) else list(np.asarray(x, dtype=object).ravel())
    out = []
    for v in vals:
        if v is None:
            out.append(None)
            continue
        if isinstance(v, (bool, np.bool_)):
            out.append(int(v))
            continue
        try:
            f = float(v.strip()) if isinstance(v, str) else float(v)
        except (TypeError, ValueError):
            out.append(None)
            continue
        if math.isnan(f) or math.isinf(f) or abs(f) >= 2147483648:
            out.append(None)
        else:
            out.append(int(math.trunc(f)))
    return out


# ═══════════════════════════════════════════════════════════════════════════
# signal_state, momentum_score
# ═══════════════════════════════════════════════════════════════════════════

def _sig_part(signal, key):
    if isinstance(signal, Mapping):
        v = signal[key]
    else:
        v = getattr(signal, key)
    return v


def _lgl(v):
    """Logischer Vektor mit NA (None/nan) -> (Werte, NA-Maske); Schnellweg für bool- und float64-Felder (seit 1.6.1)."""
    a = np.asarray(v.to_numpy() if isinstance(v, (pd.Series, pd.Index)) else v)
    if a.dtype == np.bool_:
        return a.ravel().astype(bool), np.zeros(a.size, dtype=bool)
    if a.dtype == np.float64:
        a = a.ravel()
        na = np.isnan(a)
        return ~na & (a != 0), na
    a = np.asarray(a, dtype=object).ravel()
    na = np.array([x is None or (isinstance(x, float) and math.isnan(x)) or x is pd.NA for x in a], dtype=bool)
    val = np.array([False if m else bool(x) for x, m in zip(a, na)], dtype=bool)
    return val, na


def _e5_signal(signal, fn, i=None):
    """Signal ``{"buy": ..., "sell": ...}``: beide vorhanden, je Wahrheitswerte oder 0/1 (NA erlaubt), gleich lang
    (R ``.e5_signal``; seit 1.6.4)."""
    ok = isinstance(signal, Mapping) and "buy" in signal and "sell" in signal
    if ok:
        lb, ls = _e5_sigvec_len(signal["buy"]), _e5_sigvec_len(signal["sell"])
        ok = lb is not None and lb == ls
    if not ok:
        if i is None:
            chk_stop("e5.signal", fn)
        chk_stop("e5.when", fn, i)
    return signal


def signal_state(signal, *, initial=False):
    """Signale in einen dauerhaften Zustand übersetzen.

    ``True`` ab einem Kaufsignal bis zum nächsten Verkaufssignal (wie die Ein-/Ausstiegslogik von
    ``simulation()``). Zeilen, in denen beide Signale ``False`` sind (z. B. innerhalb eines Hysterese-Bands) oder
    beide ``True``, ändern den Zustand nicht. So lassen sich Signale als "investiert ja/nein" auswerten oder als
    Bedingung in ``tactical_rules()`` verwenden (dort geschieht die Umwandlung automatisch).

    Args:
        signal: ``{"buy": ..., "sell": ...}`` mit logischen Vektoren gleicher Länge (z. B. aus ``signal_sma()``);
            NA vorher durch ``False`` ersetzen (die Signal-Bausteine liefern keine NA).
            Seit 1.6.4 nur TRUE/FALSE oder 0/1 (NA erlaubt) und gleiche Länge, sonst Fehler.
        initial: Logischer Zustand vor dem ersten Signal (Standard ``False`` = nicht investiert).

    Returns:
        Logischer Vektor gleicher Länge (``True`` = investiert).

    Beispiel::

        import numpy as np, simlev
        x = np.array([100, 102, 105, 103, 99, 97, 100, 104])
        print(simlev.signal_state({"buy": x > 101, "sell": x < 98}))
    """
    _e5_signal(signal, "signal_state")                     # seit 1.6.4
    initial = chk_bool1(initial, "signal_state", "initial")
    bv, sv = _sig_part(signal, "buy"), _sig_part(signal, "sell")
    # Text lehnt _e5_signal ab wie R (seit 1.6.4 ohne die Fehler von R's ifelse(b & !s, …), bis dahin bei
    # pandas-Text nur aus NA erreichbar)
    b, bna = _lgl(bv)
    s, sna = _lgl(sv)
    # buy und sell gleich lang (_e5_signal; seit 1.6.4 ohne Recyceln); seit 1.7.0 im Kern (sl_sig_state)
    st = np.empty(len(b), dtype=bool)
    _ext.slc_sig_state(np.where(bna, np.nan, b.astype(np.float64)), np.where(sna, np.nan, s.astype(np.float64)),
                       bool(initial), st)
    return st


def _weights_ok(w, m):
    """Gewichte je Rückblick (seit 1.6.6): Zahlen (kein Wahrheitswert), eindimensional, Länge m, endlich (R
    ``is.numeric``, ``is.finite``)."""
    if isinstance(w, (str, bytes, Mapping, pd.DataFrame)) or isinstance(w, (bool, np.bool_)):
        return None
    if isinstance(w, (int, float, np.integer, np.floating)):
        w = [w]
    if isinstance(w, pd.Series):
        w = w.to_numpy()
    if isinstance(w, np.ndarray):
        if w.ndim != 1 or w.dtype.kind not in "fiu":
            return None
        v = w.astype(np.float64)
    elif isinstance(w, (list, tuple)):
        if not all(isinstance(e, (int, float, np.integer, np.floating)) and not isinstance(e, (bool, np.bool_))
                   for e in w):
            return None
        v = np.asarray(w, dtype=np.float64)
    else:
        return None
    if v.size != m or not np.all(np.isfinite(v)):
        return None
    return v


def momentum_score(data, assets, *, lookbacks=(1, 3, 6, 12), type=("average", "13612w"), weights=None,  # noqa: A002
                   unit=("months", "days")):
    """Momentum-Score: mittlere Rendite über mehrere Rückblicke (Kalendermonate).

    Mittlere Rendite über mehrere Rückblicke (Monate, kalenderbasiert) je Anlage, z. B. der "13612"-Score (1, 3,
    6, 12 Monate). Mit ``type = "13612w"`` gewichtet wie bei Keller & Keuning: (12 r_1 + 4 r_3 + 2 r_6 + r_12) /
    4. Seit 1.6.6 mit eigenen Gewichten je Rückblick (``weights``: Score w_1 r_1 + w_2 r_2 +
    …, Summe von links; ``weights=[3, 1, 0.5, 0.25]`` zu ``lookbacks=[1, 3, 6, 12]`` ist bis auf Rundung gleich
    ``"13612w"``) und Rückblicken in Handelstagen (``unit="days"``: Kurs des Handelstags d
    Handelstage vor dem letzten Handelstag der Zeile; Handelstage je Anlage wie bei den Indikatoren, siehe
    ``series_trading_days()``: Attribut ``filled`` der Tabelle, ohne ``filled`` bei Kalendertagsdaten mit
    Sonntagszeilen nur Tage mit verändertem Kurs, Zeilen ohne Kurs zählen nicht; das Ergebnis des letzten
    Handelstags gilt auch für die folgenden übrigen Zeilen).

    Args:
        data: DataFrame mit Spalte ``date`` (Klasse Date) und Kursspalten (Niveaus).
            Seit 1.6.4 Datum aufsteigend ohne NA, Kursspalten numerisch (kein Faktor).
        assets: Zeichenvektor der Kursspalten.
        lookbacks: Rückblicke in Kalendermonaten (Standard ``[1, 3, 6, 12]``); bei ``type = "13612w"`` ignoriert.
            Seit 1.6.4 ganze Zahlen von 1 bis 1200 (kein Blick in die Zukunft); seit 1.6.6 mit ``unit="days"``
            Handelstage, ganze Zahlen von 1 bis 36525.
        type: ``"average"`` (Standard; ungewichtetes Mittel der Renditen) oder ``"13612w"`` (gewichtet, Rückblicke
            fest 1, 3, 6, 12).
        weights: Seit 1.6.6: Gewichte je Rückblick (endliche Zahlen, eine je Rückblick; Standard ``None`` = wie
            ``type``); nicht mit ``"13612w"``.
        unit: Seit 1.6.6: Einheit der Rückblicke, ``"months"`` (Standard, Kalendermonate) oder ``"days"``
            (Handelstage, ganze Zahlen 1 bis 36525); ``"days"`` nicht mit ``"13612w"``.

    Returns:
        Numerische Matrix Zeilen von ``data`` x ``assets`` mit dem Score als Anteil (NA, solange die Historie für
        den längsten Rückblick zu kurz ist).

    Details:
        Die Rendite r_m je Zeile ist der aktuelle Kurs geteilt durch den Kurs der letzten Zeile mit Datum am oder
        vor dem Tag m Monate zuvor, minus 1 (als Anteil, 0.05 = 5 %). Hat der Zielmonat weniger Tage, gilt sein
        letzter Tag (31.03. minus 1 Monat = 28.02. bzw. 29.02.; in 0.5.0 (Vorfassung vor den Korrekturen) lief der
        Rückblick wie bei ``seq.Date()`` in den Folgemonat über, z. B. auf den 02.03.). Lücken in den Kursen
        werden per LOCF gefüllt; Handels- und Kalendertagsdaten funktionieren gleichermassen. Grundlage für
        ``tactical_rotation()``.

    Beispiel::

        import numpy as np, pandas as pd, simlev
        rng = np.random.default_rng(1)
        n = 730
        d = pd.DataFrame({"date": pd.date_range("2020-01-01", periods=n)})
        d["aktien"] = 100 * np.cumprod(1 + rng.normal(3e-4, 0.01, n))
        d["anleihen"] = 100 * np.cumprod(1 + rng.normal(1e-4, 0.003, n))
        ms = simlev.momentum_score(d, ["aktien", "anleihen"])
        print(ms.tail(3))
    """
    fn = "momentum_score"
    type = _e5_choice(type, ("average", "13612w"), fn, "type")  # noqa: A001
    unit = _e5_choice(unit, ("months", "days"), fn, "unit")       # seit 1.6.6
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    from ._gnu_data_prep import _sl_sort_rows, _sl_zurueck
    data, _o = _sl_sort_rows(data, fn)
    if _o is not None:
        return _sl_zurueck(momentum_score(data, assets, lookbacks=lookbacks, type=type, weights=weights, unit=unit), _o)
    d = _days(_e5_data_dates(data, fn, "momentum_score: data$date"))   # seit 1.6.4
    n = len(d)
    assets = _e5_names(assets, fn, "assets")
    if unit == "months":
        _e5_lookbacks(lookbacks, fn)                      # seit 1.6.4 ganze Zahlen 1 bis 1200
    else:
        chk_nofactor(lookbacks, fn, "lookbacks")
        chk_intvec(lookbacks, fn, "lookbacks", lo=1)
        chk_max(lookbacks, 36525, fn, "lookbacks")
    miss = _setdiff(assets, _df_names(data))
    if miss:
        raise ValueError(chk_msg("m.momentum_score", ", ".join(miss)))
    _e5_numcols(data, assets, fn)
    if type == "13612w" and (weights is not None or unit == "days"):
        chk_stop("i2.typ_13612w", fn)
    if weights is not None:
        chk_nofactor(weights, fn, "weights")
        nlb = len(np.atleast_1d(np.asarray(lookbacks, dtype=object)))
        weights = _weights_ok(weights, nlb)
        if weights is None:
            chk_stop("i2.weights", fn, nlb)
    if type == "13612w":
        lookbacks = [1, 3, 6, 12]
    styp = 2 if weights is not None else 1 if type == "13612w" else 0
    lookbacks = list(np.atleast_1d(np.asarray(lookbacks, dtype=object)))
    # seit 1.6.0 im Kern (sl_mom_score: Rückblickzeilen ganzzahlig, LOCF, Renditen, Scores); seit 1.7.0 immer (bis
    # 1.6.6 außerhalb der Jahre 1000 bis 9000 ein eigener Rückfallzweig)
    lb = [_as_int1(m)[0] for m in lookbacks]
    dv = np.asarray(d, dtype=np.float64)
    if lb and (np.isnan(dv).any() or np.any(np.diff(dv) < 0)):     # wie findInterval in R (seit 1.6.0 auch hier)
        from ._r.linalg import RError
        raise RError("'vec' must be sorted non-decreasingly and not contain NAs")

    def hmask(a):
        # seit 1.6.6: unit = "days" zählt Handelstage je Anlage wie die Indikatoren (Kern
        # trading_mask, Modus "auto": Attribut filled, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Zeilen ohne Kurs zählen nicht,
        # seit 1.7.0 Regel "wert" der Maske statt im Kern der Scores)
        from . import _ind_indicators as _ind_ind, _gnu_indicators as _ind_gnu
        x = np.ascontiguousarray(_num(_col(data, a)), dtype=np.float64)
        dd = np.ascontiguousarray(dv, dtype=np.float64)
        return _ind_ind._mask(x, _ind_ind._filled(data, a, dd), dd, _ind_gnu._MASK["auto"], _ind_gnu._HANDEL["wert"])[0]

    X = np.empty((len(assets), n))
    for j, a in enumerate(assets):
        X[j] = _num(_col(data, a))
    S = np.empty((len(assets), n))
    M = None
    if unit == "days":
        M = np.empty((len(assets), n), dtype=np.int32)
        for j, a in enumerate(assets):
            M[j] = hmask(a)
    _ext.slc_mom_score(np.ascontiguousarray(dv), np.asarray(lb, dtype=np.int32), X, styp, S, int(unit == "days"),
                       None if weights is None else np.ascontiguousarray(weights, dtype=np.float64), M)
    return pd.DataFrame(np.ascontiguousarray(S.T), columns=assets)


# ═══════════════════════════════════════════════════════════════════════════
# tactical_rotation
# ═══════════════════════════════════════════════════════════════════════════

def _rot_vol(data, a, day, n):
    """Schwankung einer Anlage für ``tactical_rotation(weighting="inverse_vol")`` (R ``.rot_vol``; seit 1.6.6):
    Wurzel des Mittels der quadrierten Log-Renditen der letzten ``n`` Handelstage, je Zeile
    (Nicht-Handelstage mit dem Vorwert, vor dem ersten vollen Fenster NA); mindestens sqrt(1e-12). Handelstage wie die
    Indikatoren (Kern ``trading_mask``, Modus "auto") mit endlichem Log-Kurs (seit 1.7.0 Regel "positiv" der Maske);
    seit 1.7.0 die Rechnung im Kern (``rot_vol``, ``core/slk_ind_signal.h``), die Warnung von ``log`` bei negativem
    Kurs aus dem Zähler des Kerns."""
    from . import _ind_indicators as _ind_ind, _gnu_indicators as _ind_gnu
    x = np.ascontiguousarray(_num(_col(data, a)), dtype=np.float64)
    mask, _, _ = _ind_ind._mask(x, _ind_ind._filled(data, a, day), day, _ind_gnu._MASK["auto"], _ind_gnu._HANDEL["positiv"])
    vol, neg = _ind_ind._rotvol(x, mask, n)
    if neg > 0:
        _sw.warn("NaNs produced", UserWarning, stacklevel=2)
    return vol


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["signal_state", "momentum_score"])


def _setdiff(a, b):
    b = set(b)
    return _unique([x for x in a if x not in b])


def _col(data, name):
    v = data[name]
    if isinstance(v, (pd.Series, pd.Index)):
        return v.to_numpy()
    return np.asarray(v)


def _num(v):
    """``as.numeric`` einer Spalte."""
    from ._kon_data_prep import _as_numeric
    return np.asarray(_as_numeric(v), dtype=np.float64)


def _e5_sigvec_len(v):
    """Länge eines Signalvektors (Wahrheitswerte oder Zahlen 0/1, NA erlaubt, eindimensional) oder ``None``."""
    if chk_is_factor(v) or isinstance(v, str):
        return None
    if isinstance(v, pd.Series) and isinstance(v.dtype, pd.StringDtype):   # pandas-Text, auch nur aus NA, wie R
        return None                                                         # NA_character_ (seit 1.6.4 )
    if isinstance(v, (bool, np.bool_, int, float, np.integer, np.floating)):
        a = np.array([v], dtype=object)
    elif isinstance(v, (list, tuple, np.ndarray, pd.Series)) or (
            isinstance(v, pd.api.extensions.ExtensionArray) and not pd.api.types.is_string_dtype(v.dtype)):   # auch pd.array (boolean mit pd.NA), Text wie R nicht
        a = np.asarray(v.to_numpy() if isinstance(v, pd.Series) else v, dtype=object)
        if a.ndim != 1:
            return None
    else:
        return None
    for e in a:
        if e is None or e is pd.NA or isinstance(e, (bool, np.bool_)):
            continue
        if isinstance(e, (int, float, np.integer, np.floating)) and (math.isnan(float(e)) or float(e) in (0.0, 1.0)):
            continue
        return None
    return len(a)


def _tac_handel(data, risky, day):
    """Handelstage der Risikoanlagen (seit 1.7.0; Kern trading_mask: Attribut filled der Spalte, sonst Regel auto, Zeilen
    ohne Kurs zählen nicht): eine Zeile zählt, wenn mindestens eine Risikoanlage handelt (R ``.tac_handel``)."""
    from ._gnu_indicators import _HANDEL, _MASK
    from ._ind_indicators import _mask
    fm = data.attrs.get("filled") if isinstance(data, pd.DataFrame) else None
    fc = [str(c) for c in fm.columns] if isinstance(fm, pd.DataFrame) and len(fm) == len(day) else []
    hd = np.zeros(len(day), dtype=bool)
    for a in risky:
        x = np.ascontiguousarray(_num(_col(data, a)), dtype=np.float64)
        f = np.asarray(fm[fm.columns[fc.index(a)]], dtype=object) == True if a in fc else None  # noqa: E712
        mk, _, _ = _mask(x, None if f is None else np.asarray(f, dtype=bool), None if f is not None else day,
                         _MASK["auto" if f is None else "filled"], _HANDEL["wert"])
        hd |= np.asarray(mk) != 0
    return hd


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)

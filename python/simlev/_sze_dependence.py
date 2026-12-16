"""Abhängigkeiten, Tail-Risiko und Drittvariablen (Gegenstück zu ``r/R/sze_dependence.R``).

Diese Datei enthält:
  _dep_sort_dates()  Zeilen nach Datum ordnen (R: ``.dep_sort_dates``).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from ._kon_data_prep import _to_date
from ._kon_util import _message as message


# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# _ipr_pruefen.py, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und sze_dependence.jl.
# ═════════════════════════════════════════════════════════════════════════════

from ._ipr_pruefen import (chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1,  # noqa: E402
                       chk_is_factor, chk_max, chk_msg, chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop,
                       SL_MAX_N)


# ═════════════════════════════════════════════════════════════════════════════
# Renditen und Pseudo-Beobachtungen
# ═════════════════════════════════════════════════════════════════════════════

def _dep_sort_dates(data, what="data"):
    """Zeilen nach Datum ordnen (R: ``.dep_sort_dates``).

    Fehlende oder doppelte Daten sind ein Fehler, unsortierte Zeilen werden
    mit Hinweis aufsteigend sortiert; ``date`` wird per ``_to_date`` in
    ``datetime64[D]`` gewandelt.
    """
    data = data.copy()
    d = _to_date(data["date"], "%s: Spalte 'date'" % what)
    data["date"] = d
    na = np.isnat(d)
    if na.any():
        idx = (np.nonzero(na)[0][:5] + 1).tolist()
        chk_stop("c.m_dep_sort_dates", what, ", ".join(str(i) for i in idx))
    days = _days(d)
    _, first = np.unique(days, return_index=True)
    if first.size < days.size:
        seen = set()
        dup = []
        dset = set()
        for v in days.tolist():
            if v in seen and v not in dset:
                dup.append(v)
                dset.add(v)
            seen.add(v)
        txt = ", ".join(_date_str(np.datetime64("1970-01-01", "D") + np.timedelta64(int(v), "D")) for v in dup[:5])
        more = " und %d weitere" % (len(dup) - 5) if len(dup) > 5 else ""
        chk_stop("c.m_dep_sort_dates_2", what, txt, more)
    if np.any(days[1:] < days[:-1]):
        message(chk_msg("bs.sortiert", what))
        o = np.argsort(days, kind="stable")
        f = data.attrs.get("filled")
        data = data.iloc[o]
        # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin ließ Python es weg, R las es falsch)
        if isinstance(f, pd.DataFrame) and len(f) == len(o):
            data.attrs["filled"] = f.iloc[o].reset_index(drop=True)
    return data


from ._ipr_pruefen import quiet_fp  # noqa: E402


quiet_fp(globals(), ["_dep_sort_dates"])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._abh_dependence import _date_str  # noqa: E402
from ._gnu_dependence import _days  # noqa: E402

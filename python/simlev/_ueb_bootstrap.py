"""Bootstrap-Pfade für Indizes, Hebelprodukte und Signale.

Diese Datei enthält:
  _summary_study()
Hüllen im Modul simlev._ext: src/_ext_ueb.cpp (slc_bst_richtung); Rechnung in slc_ueb_bst.cpp (src/core/, Kopien
  von core/).
"""
from __future__ import annotations


import numpy as np
import pandas as pd

from . import _ext
from ._kon_util import _unique as _uniq


def _summary_study(obj, metrics=("cagr", "ttwror", "max_drawdown", "sharpe", "ulcer_index", "final_value"),
                   probs=(0.05, 0.25, 0.5, 0.75, 0.95)):
    probs = _check_probs(probs, "summary")   # seit 1.6.5
    tab = obj["results"]
    # ein einzelner Name als Text gilt als ein Name (seit 1.6.4; bis 1.6.3 von list() in Buchstaben zerlegt)
    metrics = [m for m in _uniq([metrics] if isinstance(metrics, str) else list(metrics)) if m in tab.columns]
    qn = _q_names(probs)
    rows = []
    for s in obj["strategies"]:
        d = tab[tab["strategy"] == s]
        for m in metrics:
            q = _wquantile(d[m].to_numpy(), d["weight"].to_numpy(), probs)
            row = {"strategy": s, "metric": m,
                   "mean": _weighted_mean(d[m].to_numpy(dtype=np.float64), d["weight"].to_numpy(), na_rm=True)}
            for k, v in zip(qn, q):
                row[k] = v
            rows.append(row)
    dist = pd.DataFrame(rows, columns=["strategy", "metric", "mean"] + qn) if rows else None
    paired = None
    if obj.get("benchmark") is not None:
        bm = obj["benchmark"]
        b = tab[tab["strategy"] == bm]
        prow = []
        for s in [x for x in obj["strategies"] if x != bm]:
            d = tab[tab["strategy"] == s]
            mm = d.merge(b, on="path", suffixes=("", ".bench"), sort=True)
            for m in metrics:
                # seit 1.7.0 im Kern (boo_wprob_paired; Richtung je Kennzahl aus dem Kern)
                a = mm[m].to_numpy(dtype=np.float64); ab = mm[m + ".bench"].to_numpy(dtype=np.float64)
                w = mm["weight"].to_numpy(dtype=np.float64)
                # seit 1.7.0 mit Wilson-Intervall (intervall 1) und Richtung 2 (neutral: Anteil größer)
                ri = _ext.slc_bst_richtung(m, 1)
                r = np.empty(12)
                x_wprob_paired = np.ascontiguousarray(np.asarray(np.concatenate([a, ab, w]), dtype=np.float64).ravel())
                _ext.boo_wprob_paired(x_wprob_paired, float(a.size), float(a.size), float(ri), 1.0, r)
                _wq_meldung(int(r[9]))
                if r[4] != 0:
                    _warn("NaNs produced")
                prow.append({"strategy": s, "metric": m, "direction": ("higher", "lower", "neutral")[ri],
                             "p_better": float(r[0]), "se": float(r[2]),
                             "diff_q05": float(r[6]), "diff_median": float(r[7]), "diff_q95": float(r[8]),
                             "p_lower": float(r[10]), "p_upper": float(r[11])})
        paired = pd.DataFrame(prow, columns=["strategy", "metric", "direction", "p_better", "se", "diff_q05",
                                             "diff_median", "diff_q95", "p_lower", "p_upper"]) if prow else None
    return SummarySimLevBootstrapStudy([
        ("distribution", dist), ("paired", paired), ("n_paths", obj["n_paths"]), ("method", obj["method"]),
        ("benchmark", obj.get("benchmark")), ("path_length", obj["path_length"]), ("burn_in", obj.get("burn_in", 0))])


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)
from ._ent_bootstrap import _weighted_mean, _wquantile, _q_names, _check_probs  # noqa: E402
from ._gnu_bootstrap import _warn  # noqa: E402
from ._stu_bootstrap import SummarySimLevBootstrapStudy, _wq_meldung  # noqa: E402

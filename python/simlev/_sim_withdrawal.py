"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/sim_withdrawal.R``.

Diese Datei enthält:
  _wd_tariff_par()  Tarifparameter für den Kern (R: ``.wd_tariff_par``, ``core/slk_sim_tariff.h``).
"""
from __future__ import annotations


import numpy as np

from . import _ext as _cext


def _wd_tariff_par(tt, church_k, use_gp):
    """Tarifparameter für den Kern (R: ``.wd_tariff_par``, ``core/slk_sim_tariff.h``)."""
    z = tt.zones
    so = tt.soli
    ft = np.empty(1)
    _cext.sim_flat_tax_rate(float(church_k), ft)                  # Satz der Abgeltungsteuer mit Kirchensteuer (Kern)
    out = [1.0 if use_gp is True else 0.0, church_k, float(ft[0]), float(so["freigrenze"]),
           float(so["satz"]), float(so["milderung"]), float(len(z))]
    for c in ("ab", "bezug", "teiler", "a", "b", "c"):
        out += [float(v) for v in z[c]]
    from ._sim_tax_tariff import _tariff_par_ext   # seit 1.6.6: Tarifwährung und Tabellenstufen (vier Werte mehr)
    out += _tariff_par_ext(tt)
    return np.array(out, dtype=np.float64)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)

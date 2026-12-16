"""Entnahme-Simulationen (Ruhestand / Decumulation), Gegenstück zu ``r/R/sim_withdrawal.R``.

Diese Datei enthält:
  _wd_tariff_par()  Tarifparameter für den Kern (R: ``.wd_tariff_par``, ``core/slk_sim_tariff.h``).
  _wd_rv()
"""
from __future__ import annotations


import numpy as np

from ._gnu_signals_core import research_vec as _rvec


def _wd_tariff_par(tt, church_k, use_gp):
    """Tarifparameter für den Kern (R: ``.wd_tariff_par``, ``core/slk_sim_tariff.h``)."""
    z = tt.zones
    so = tt.soli
    out = [1.0 if use_gp is True else 0.0, church_k, float(_wd_rv(13, (), [church_k], 1)[0]), float(so["freigrenze"]),
           float(so["satz"]), float(so["milderung"]), float(len(z))]
    for c in ("ab", "bezug", "teiler", "a", "b", "c"):
        out += [float(v) for v in z[c]]
    from ._sim_tax_tariff import _tariff_par_ext   # seit 1.6.6: Tarifwährung und Tabellenstufen (vier Werte mehr)
    out += _tariff_par_ext(tt)
    return np.array(out, dtype=np.float64)


def _wd_rv(art, x, par, nout):
    """Rechnungen der Entnahme im Kern (seit 1.7.0; ``research_vec`` op 57, Arten in ``core/slk_iba_verteiler.h``)."""
    return _rvec(57, np.asarray(x, dtype=np.float64), np.concatenate(([float(art)], np.asarray(par, dtype=np.float64))),
                 nout)


# Namen aus den Teilen desselben Ursprungsmoduls, erst hier eingebunden (nur Rümpfe nutzen sie)

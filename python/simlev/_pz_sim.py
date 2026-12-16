"""Prüfzugang SIM: Funktionen, die nur die Tests rufen (aus _sim_base, _sim_tax_tariff)."""

import numpy as np

from ._ipr_pruefen import quiet_fp
from ._r.rnum import NA_REAL as NA
from ._sim_base import _skew_kurt
from ._sim_base import _xirr_rate
from ._sim_tax_tariff import _tariff_kern

__all__ = [
    "calculate_skewness", "calculate_kurtosis", "xirr_rate", "_tariff_x", "_tariff_income_tax", "_tariff_soli",
    "_tariff_marginal"
]


# ── Öffentliche Helfer für andere Module (Namen wie in R) ──────────────────

def calculate_skewness(x, na_rm: bool = True) -> float:
    """``calculate_skewness(x, na.rm = TRUE)`` (Stichproben-Schiefe wie in sim_simulation.R)."""
    o = _skew_kurt(np.asarray(x, dtype=np.float64).ravel(), na_rm, True)
    return NA if o[2] != 0 else float(o[0])


def calculate_kurtosis(x, na_rm: bool = True, excess: bool = True) -> float:
    """``calculate_kurtosis(x, na.rm = TRUE, excess = TRUE)`` (Stichproben-Kurtosis wie in sim_simulation.R)."""
    o = _skew_kurt(np.asarray(x, dtype=np.float64).ravel(), na_rm, excess)
    return NA if o[3] != 0 else float(o[1])


def xirr_rate(t, amount, end_value: float, horizon: float) -> float:
    """``.xirr_rate()``: geldgewichtete Rendite p. a. (interner Zinsfuß) wie in ``simulation()``."""
    return _xirr_rate(np.asarray(t, dtype=np.float64), np.asarray(amount, dtype=np.float64), float(end_value),
                      float(horizon))


def _tariff_x(t, zve: float) -> float:
    """x nach § 32a EStG in der Tarifwährung (R ``.tariff_x``; seit 1.7.0 im Tarifkern)."""
    return float(_tariff_kern(t, zve, 4)[0])


def _tariff_income_tax(t, zve: float) -> float:
    """Tarifliche Einkommensteuer in EUR (R ``.tariff_income_tax``; seit 1.7.0 im Tarifkern ``core/slk_sim_tariff.h``)."""
    return float(_tariff_kern(t, zve, 1)[0])


def _tariff_soli(t, est: float) -> float:
    """Solidaritätszuschlag in EUR (R ``.tariff_soli``; seit 1.7.0 im Tarifkern)."""
    return float(_tariff_kern(t, est, 2)[0])


def _tariff_marginal(t, zve: float) -> float:
    """Grenzsteuersatz in Prozent (R ``.tariff_marginal``; seit 1.7.0 im Tarifkern)."""
    return float(_tariff_kern(t, zve, 5)[0])


quiet_fp(globals(), ["calculate_skewness", "calculate_kurtosis", "xirr_rate"])

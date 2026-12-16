"""Prüfzugang ENT: Funktionen, die nur die Tests rufen (aus _ent_withdrawal)."""

import numpy as np

from ._ent_withdrawal import _dates_days
from ._ipr_pruefen import quiet_fp
from ._ueb_util import _kal_period_last

__all__ = ["_period_ends"]


def _period_ends(dates, frequency):
    """Letzte Zeile je Kalenderperiode (1-basiert), R: ``.period_ends`` (seit 1.7.0 im Kern ``sl_kal_period_last``)."""
    return _kal_period_last(_dates_days(dates).astype(np.float64),
                            frequency if frequency in ("year", "quarter") else "month")


quiet_fp(globals(), ["_period_ends"])

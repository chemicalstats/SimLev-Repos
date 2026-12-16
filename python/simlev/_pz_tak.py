"""Prüfzugang TAK: Funktionen, die nur die Tests rufen (aus _tak_tactical)."""

import numpy as np
import pandas as pd

from ._ipr_pruefen import quiet_fp
from ._tak_tactical import _as_weights_m

__all__ = ["_as_weights"]


def _as_weights(dates, W, source=""):
    """``.as_weights``: Gewichts-Frame bauen und prüfen (nicht endlich, negativ -> 0,
    Zeilen auf Summe 1)."""
    if isinstance(W, pd.DataFrame):
        cols = [str(c) for c in W.columns] if not isinstance(W.columns, pd.RangeIndex) else None
        M = W.to_numpy(dtype=np.float64)
    else:
        cols = None
        M = np.asarray(W, dtype=np.float64)
        if M.ndim == 1:
            M = M.reshape(-1, 1)
    return _as_weights_m(dates, M, cols, source)


quiet_fp(globals(), ["_as_weights"])

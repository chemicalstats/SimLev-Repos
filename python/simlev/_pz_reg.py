"""Prüfzugang REG: Funktionen, die nur die Tests rufen (aus _reg_regimes)."""

import numpy as np

from ._ipr_pruefen import chk_stop
from ._ipr_pruefen import quiet_fp

__all__ = ["_hmm_viterbi"]


def _hmm_viterbi(lB, lA, lp0):
    """Viterbi-Pfad (1-basiert) aus Log-Emissionen, Log-Übergangsmatrix, Log-Start."""
    lB = np.asarray(lB, dtype=np.float64)
    lA = np.asarray(lA, dtype=np.float64)
    # seit 1.6.5 über den Kern (sl_hmm_viterbi, erstes Maximum); seit 1.7.0 mit NA/NaN in allen Sprachen die Meldung
    # rs.viterbi_na (bis 1.6.6 je Sprache ein anderer Weg)
    if np.isnan(lB).any() or np.isnan(lA).any() or np.isnan(np.asarray(lp0, dtype=np.float64)).any():
        chk_stop("rs.viterbi_na", "regime_hmm")
    from ._pz_gmo import hmm_viterbi
    return np.asarray(hmm_viterbi(lB, lA, np.asarray(lp0, dtype=np.float64)), dtype=np.int64)


quiet_fp(globals(), ["_hmm_viterbi"])

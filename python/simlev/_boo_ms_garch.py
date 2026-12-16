"""Eigene ML-Schätzung des MS-GARCH-Modells (Gegenstück zu ``r/R/boo_ms_garch.R``).

Modell nach Haas, Mittnik und Paolella (2004): K Regime, je Regime ein
GARCH(1,1)- (``"sGARCH"``) oder GJR-GARCH(1,1)-Varianzpfad
(``"gjrGARCH"``); die Varianzpfade aller Regime laufen parallel;
Normalverteilung mit Mittelwert 0; Regimewechsel als Markov-Kette.
Likelihood über den Hamilton-Filter, Maximierung mit BFGS auf eigener
Parametrisierung auf R^p, deterministische Startwerte (kein Zufall): volles HMM-EM
und Rangeinteilung der Volatilität, je mit kleinem Raster. Seit 1.0.0
rechnet die Schätzung wie in R ganz in der C-Bibliothek slc
(:func:`simlev._gmo_lib_models.ms_garch_fit`); seit 1.0.0 entfallen der frühere Filter-Port und die
Umrechnung der Parameter (``_ms_garch_unpack``/``_pack``). Genutzt von ``_boo_bootstrap._prepare_ms_info`` für
die Verfahren ``"ms_garch"``, ``"ms_ar_garch_m"`` und ``"tvtp_ms_garch"``.

Wie in R sind Summen weniger Werte fortlaufende double-Additionen (nicht
``sum``, das in R in ``long double`` summiert). Nur interne Funktionen.
"""
from __future__ import annotations

from . import _gmo_lib_models as _slm_gmo

__all__: list[str] = []


def _ms_garch_fit(y, K, model, cores=1):
    """MS-GARCH-Modell per Maximum Likelihood schätzen (``.ms_garch_fit``, eigene Fassung).

    Args:
        y: Numerischer Vektor (Tagesrenditen als Anteil, Mittelwert 0 angenommen).
        K: Anzahl Regime (ganze Zahl >= 2).
        model: Varianzmodell je Regime: ``"sGARCH"`` oder ``"gjrGARCH"``.

    Returns:
        dict ``omega``, ``alpha``, ``beta``, ``gamma``, ``P``, ``regimes``,
        ``s2``, ``loglik``, ``convergence``: Parameter je Regime (aufsteigend
        nach unbedingter Varianz omega / (1 - alpha - gamma/2 - beta)
        sortiert; gamma = 0 bei ``"sGARCH"``), Übergangsmatrix P (Zeile =
        von), Viterbi-Pfad (ganze Zahlen 1 bis K), vorhergesagte
        Mischungsvarianz s2[t] = sum_k P(s_t = k | F_{t-1}) h[t, k],
        Log-Likelihood und Konvergenzcode des besten BFGS-Laufs.

    Seit 1.0.0 wie R ganz in der C-Bibliothek slc (``_gmo_lib_models.ms_garch_fit``):
    Starts aus HMM-EM und Rangeinteilung, BFGS von allen Rasterpunkten beider Familien (sGARCH 12,
    gjrGARCH 20), mit analytischem Gradienten; GJR je Regime mit alpha + gamma >= 0,
    also auch gamma < 0. ``cores`` Threads für die Starts (Ergebnis unabhängig davon; Standard 1).
    """
    return _slm_gmo.ms_garch_fit(y, K, model, cores)


# Rechnen mit NA (signalisierendes NaN) ohne numpy-Warnung "invalid value" wie in R (gemeinsamer Helfer)
from ._ipr_pruefen import quiet_fp  # noqa: E402

quiet_fp(globals(), ["_ms_garch_fit"])

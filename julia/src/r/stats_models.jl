# Herkunft:           nachgebildet nach R 4.3.3, src/library/stats/R/lm.R (Zugriffe), p.adjust.R,
#                     ecdf.R, ave.R, aggregate.R
# Rechte:             The R Core Team, teils Robert Gentleman und Ross Ihaka, The R Foundation (laut
#                     Kopf der jeweiligen R-Quelle)
# Lizenz der Vorlage: GPL (>= 2) laut Kopf der R-Quellen; in SimLev unter GPL-3
# Änderungen:         Übertragung nach Python bzw. Julia (Julia nach der Python-Fassung) im von
#                     SimLev genutzten Umfang; seit 1.6.0 rechnen p.adjust und ecdf im C-Kern
#                     core/slc_gmo_rbase_models.cpp (sl_r_p_adjust, sl_r_ecdf).
# Generische Zugriffe coef, fitted, residuals sowie p_adjust, ecdf, ave und aggregate aus R 4.3.3
# stats/R/lm.R (Zugriffe), p.adjust.R, ecdf.R, ave.R und aggregate.R; Python: _r/stats_models.py.
# Teil des Untermoduls RStats (eingebunden in stats.jl).
#
# Seit 1.0.0 entfallen lm_fit, lm, poly, summary_lm, glm/r_binomial, t_test und das
# generische predict: SimLev rechnet kleinste Quadrate, Logit-IRLS, Polynomfit, r² und den
# Welch-Test selbst (C-Bibliothek slc, SimLev.SLib).

# ── generische Zugriffe ──────────────────────────────────────────────────


"`coef(obj)`."
coef(obj) = obj["coefficients"]
"`fitted(obj)`."
fitted(obj) = obj["fitted.values"]
"`residuals(obj)` (Antwort-Residuen)."
residuals(obj) = obj["residuals"]


# ── p.adjust / ecdf / ave / aggregate ────────────────────────────────────

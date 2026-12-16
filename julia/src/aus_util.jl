# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.7.0; `research_vec` op 59, Arten
in `core/slk_por_research.h`; SignalsCore ist erst zur Laufzeit geladen)."""
_da_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(59, Float64[Float64(v) for v in x],
                                                            Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

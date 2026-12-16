# =============================================================================
#  ent_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .near_eq()
# =============================================================================



# Vergleich mit Toleranz (seit 1.6.5): a und b gelten als gleich, wenn
# |a - b| <= 1e-12 * max(1, |a|, |b|) (relativ 1e-12, fuer Werte unter 1 absolut 1e-12); NA ergibt NA
# (seit 1.7.0 im Kern, core/slc_gnu_num.h sl_near_eq3 ueber gnu_pow1m, gnu_cagr_q, gnu_log1mr2, gnu_geo_ret, gnu_geo_ann, gnu_near_eq: TRUE, FALSE oder NA wie bisher)
.near_eq <- function(a, b, tol = 1e-12) {
  o <- as.logical(.Call(C_gnu_near_eq, as.numeric(c(a, b)), length(a), length(b), tol, .num_n(a, b)))
  if (length(a) == length(o) && !is.null(at <- attributes(a))) attributes(o) <- at
  o
}

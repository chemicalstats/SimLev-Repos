# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra und Glaettung (Teil).
#
# Diese Datei enthaelt:
#   .sl_poly_fit()
# .Call-Huellen: src/b_ind.cpp (C_sl_ana_polyfit), registriert in src/init.cpp; Rechnung in slc_ind_ana.cpp,
#   slc_ind_ana.h (Kopien von core/).


# ── Polynom (seit 1.7.0 im Kern) ──

# Polynom-Kleinstquadrate vom Grad d (ersetzt lm(y ~ poly(x, d))): Basis 1, z, z^2, ..., z^d mit
# z = (x - mean(x)) / sd(x); angepasste Werte und r^2 = 1 - RSS/TSS haengen nicht von der Basis ab. Seit 1.7.0 im Kern
# (sl_ana_polyfit, core/slc_ind_ana.cpp; Loesung ueber sl_lsfit wie .sl_lsfit); der Welch-Test von signal_analysis liegt
# seither in sl_ana_bins.
.sl_poly_fit <- function(x, y, degree) {
  x <- as.double(x); y <- as.double(y); degree <- as.integer(degree)
  f <- .Call(C_sl_ana_polyfit, x, y, degree)
  names(f$coefficients) <- c("(Intercept)", if (degree >= 1L) c("z", if (degree >= 2L) paste0("z^", 2:degree)))
  # seit 1.7.0 degree = tatsaechlicher Grad (hoechste Potenz mit geschaetztem Koeffizienten; bis 1.6.6 der verlangte)
  list(coefficients = f$coefficients, fitted = f$fitted, degree = f$grad,
       basis = c(center = f$basis[1], scale = f$basis[2]), r_squared = f$r_squared)
}

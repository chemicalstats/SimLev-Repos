# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra (Teil).
#
# Diese Datei enthaelt:
#   .sl_dvec()
#   .sl_lsfit()
#   .sl_dmat()
# .Call-Huellen: src/b_gla.cpp (C_sl_lsfit, C_gla_lsfit_resid), registriert in src/init.cpp; Rechnung in
#   slc_gla_linalg.h, slc_gla_lsq.cpp und slk_gla_research.h (Kopien von core/).


.sl_dvec <- function(x) { x <- as.double(x); attributes(x) <- NULL; x }

# lm.fit/lm.wfit/qr.coef: Householder-QR mit begrenzter Spaltenpivotisierung (tol wie lm);
# ausgefallene Koeffizienten NA; pivot 1-basiert
.sl_lsfit <- function(x, y, w = NULL, tol = 1e-7, pivot = 1L) {
  X <- .sl_dmat(x)
  res <- .Call(C_sl_lsfit, X, .sl_dvec(y), if (is.null(w)) NULL else .sl_dvec(w), as.double(tol),
               as.double(pivot))
  if (!is.null(colnames(X))) names(res$coefficients) <- colnames(X)
  # Residuen seit 1.7.0 im Kern
  res$residuals <- .Call(C_gla_lsfit_resid, as.numeric(c(.sl_dvec(y), res$fitted.values)), length(res$fitted.values))
  res
}

# double-Matrix (Vektor als Spaltenmatrix), dimnames bleiben
.sl_dmat <- function(x) {
  if (!is.matrix(x)) x <- matrix(as.double(x), ncol = 1L)
  else if (!is.double(x)) storage.mode(x) <- "double"
  x
}

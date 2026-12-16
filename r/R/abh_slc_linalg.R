# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra und Glaettung (Teil).
#
# Diese Datei enthaelt:
#   .sl_lsfit()
# .Call-Huellen: src/b_gla.cpp (C_sl_lsfit), registriert in src/init.cpp; Rechnung in slc_gla_linalg.h,
#   slc_gla_lsq.cpp (Kopien von core/).


# ── kleinste Quadrate, Logit-IRLS ────────────────────────────────────────────

# lm.fit/lm.wfit/qr.coef: Householder-QR mit begrenzter Spaltenpivotisierung (tol wie lm);
# ausgefallene Koeffizienten NA; pivot 1-basiert
.sl_lsfit <- function(x, y, w = NULL, tol = 1e-7, pivot = 1L) {
  X <- .sl_dmat(x)
  res <- .Call(C_sl_lsfit, X, .sl_dvec(y), if (is.null(w)) NULL else .sl_dvec(w), as.double(tol),
               as.double(pivot))
  if (!is.null(colnames(X))) names(res$coefficients) <- colnames(X)
  res$residuals <- .bcs_rv(12, c(.sl_dvec(y), res$fitted.values), nout = length(res$fitted.values))   # seit 1.7.0 im Kern
  res
}

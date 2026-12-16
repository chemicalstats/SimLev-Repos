# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra und Glaettung (Teil).
#
# Diese Datei enthaelt:
#   .sl_dvec()
#   .sl_matmul()  x %*% y mit den Vektorregeln von %*%
#   .sl_smspline_fit()
#   .sl_smspline_predict()  predict(fit, x)$y; ausserhalb der Knoten lineare Fortsetzung
# .Call-Huellen: src/b_gla.cpp (C_sl_matmul, C_sl_smspline_fit, C_sl_smspline_predict), registriert in src/init.cpp;
#   Rechnung in slc_gla_linalg.h, slc_gla_matmul.cpp, slc_gla_spline.cpp (Kopien von core/).


.sl_dvec <- function(x) { x <- as.double(x); attributes(x) <- NULL; x }

# ── Matrixprodukt ────────────────────────────────────────────────────────────

# x %*% y mit den Vektorregeln von %*%
.sl_matmul <- function(x, y) {
  if (is.double(x) && is.double(y) && is.matrix(x) && is.matrix(y)) return(.Call(C_sl_matmul, x, y))
  xm <- is.matrix(x); ym <- is.matrix(y)
  if (!xm && !ym) {
    nx <- length(x); ny <- length(y)
    if (nx == ny) { X <- matrix(as.double(x), 1L); Y <- matrix(as.double(y), ncol = 1L) }
    else if (nx == 1L) { X <- matrix(as.double(x), 1L); Y <- matrix(as.double(y), 1L) }
    else if (ny == 1L) { X <- matrix(as.double(x), ncol = 1L); Y <- matrix(as.double(y), 1L) }
    else stop("%m%: nicht passende Argumente", call. = FALSE)
  } else if (!xm) {
    Y <- .sl_dmat(y)
    X <- if (length(x) == nrow(Y)) matrix(as.double(x), 1L)
         else if (nrow(Y) == 1L) matrix(as.double(x), ncol = 1L)
         else stop("%m%: nicht passende Argumente", call. = FALSE)
  } else if (!ym) {
    X <- .sl_dmat(x)
    Y <- if (length(y) == ncol(X)) matrix(as.double(y), ncol = 1L)
         else if (ncol(X) == 1L) matrix(as.double(y), 1L)
         else stop("%m%: nicht passende Argumente", call. = FALSE)
  } else {
    X <- .sl_dmat(x); Y <- .sl_dmat(y)
  }
  .Call(C_sl_matmul, X, Y)        # Fehler und dimnames (rownames(x), colnames(y)) in der Huelle
}

`%m%` <- function(x, y) .sl_matmul(x, y)

# ── Glaettungsspline ─────────────────────────────────────────────────────────

# smooth.spline(x, y, w, cv = FALSE): Knoten an allen verschiedenen x, lambda per GCV (NULL)
.sl_smspline_fit <- function(x, y, w = NULL, lambda = NULL)
  .Call(C_sl_smspline_fit, .sl_dvec(x), .sl_dvec(y), if (is.null(w)) NULL else .sl_dvec(w),
        if (is.null(lambda)) 0 else as.double(lambda))

# predict(fit, x)$y; ausserhalb der Knoten lineare Fortsetzung
.sl_smspline_predict <- function(fit, x)
  .Call(C_sl_smspline_predict, fit$x, fit$y, fit$gam, .sl_dvec(x))

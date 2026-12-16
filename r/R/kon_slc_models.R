# Huellen der Modelle der C-Bibliothek slc (SimLev core) (Teil).
#
#   .sl_backcast_fit(prob, ...)     Fit mehrerer Parameter in backcast_fit ganz in C (seit 1.7.0 alle
#                                   Rechenteile von backcast_fit und backcast: .sl_backcast_*)
#
# Diese Datei enthaelt: .sl_backcast_obj(), .sl_backcast_grid(), .sl_backcast_fit1(), .sl_backcast_diag(),
#   .sl_backcast_prep(), .sl_backcast_mr(), .sl_backcast_lag(), .sl_backcast_window(), .sl_backcast_regpairs(),
#   .sl_backcast_fitset(), .sl_backcast_k0(), .sl_backcast_chain(), .sl_backcast_resid(), .sl_mmat().
# .Call-Huellen: src/b_kon.cpp (C_sl_backcast_chain, C_sl_backcast_diag, C_sl_backcast_fit, C_sl_backcast_fit1,
#   C_sl_backcast_fitset, C_sl_backcast_grid, C_sl_backcast_k0, C_sl_backcast_lag, C_sl_backcast_mr,
#   C_sl_backcast_obj, C_sl_backcast_prep, C_sl_backcast_regpairs, C_sl_backcast_resid, C_sl_backcast_window),
#   registriert in src/init.cpp; Rechnung in slc_kon_backcast.cpp, slc_models.h (Kopien von core/).



# ── Backcast ────────────────────────────────────────────────────────────

# Zielfunktion von backcast_fit in C: prob = .bc_cprob(...) (r/R/kon_backcast.R), par = c(drag, spread,
# beta), fit = Indizes 1 drag, 2 spread, 3 beta; list(value, gradient) (gradient nur bei grad = TRUE)
.sl_backcast_obj <- function(prob, par, fit, grad = FALSE)
  .Call(C_sl_backcast_obj, prob, as.double(par), as.integer(fit), as.logical(grad))

# Fit wie .sl_optim(method = "L-BFGS-B") ganz in C (projizierter BFGS, analytischer Gradient fuer
# rmse, mse und hybrid, sonst zentrale Differenzen); list(par, value, convergence), mit rand = TRUE zusaetzlich rand
# (Bit k: Parameter k am Rand)
.sl_backcast_fit <- function(prob, par0, fit, lower, upper, rand = FALSE)
  .Call(C_sl_backcast_fit, prob, as.double(par0), as.integer(fit), as.double(lower), as.double(upper), isTRUE(rand))
.sl_backcast_grid <- function(prob, par0, which, grid, metrics)
  .Call(C_sl_backcast_grid, prob, as.double(par0), as.integer(which), as.double(grid), isTRUE(metrics))
.sl_backcast_fit1 <- function(prob, par0, which, lower, upper, tol)
  .Call(C_sl_backcast_fit1, prob, as.double(par0), as.integer(which), as.double(lower), as.double(upper), as.double(tol))
.sl_backcast_diag <- function(r, pos, logp, day)
  .Call(C_sl_backcast_diag, as.double(r), as.integer(pos), as.double(logp), as.double(day))
.sl_backcast_prep <- function(idx, day, ter, rate, leverage, geometric, ter_basis, rate_basis, lag)
  .Call(C_sl_backcast_prep, as.double(idx), as.double(day), as.double(ter), as.double(rate), as.double(leverage),
        isTRUE(geometric), as.double(ter_basis), as.double(rate_basis), as.integer(lag))
.sl_backcast_mr <- function(modell, x, c1, c2, leverage, ab, sp, dr, par)
  .Call(C_sl_backcast_mr, as.integer(modell), if (!is.null(x)) as.double(x), if (!is.null(c1)) as.double(c1),
        if (!is.null(c2)) as.double(c2), as.double(leverage), if (!is.null(ab)) as.double(ab), as.double(sp), as.double(dr),
        as.double(par))
.sl_backcast_lag <- function(x, prod, leverage) .Call(C_sl_backcast_lag, as.double(x), as.double(prod), as.double(leverage))
.sl_backcast_window <- function(prod, idx, day, start, end, lo = 0L, hi = 0L)
  .Call(C_sl_backcast_window, as.double(prod), as.double(idx), as.double(day), as.double(start), as.double(end),
        as.integer(lo), as.integer(hi))
.sl_backcast_regpairs <- function(prod, x, dd, pos, lo)
  .Call(C_sl_backcast_regpairs, as.double(prod), as.double(x), as.double(dd), as.integer(pos), as.integer(lo))
.sl_backcast_fitset <- function(modell, leverage, fit) .Call(C_sl_backcast_fitset, as.integer(modell), as.double(leverage), as.integer(fit))
.sl_backcast_k0 <- function(prod, day, modus, sday) .Call(C_sl_backcast_k0, as.double(prod), as.double(day), as.integer(modus), as.double(sday))
.sl_backcast_chain <- function(prod, idx, r_mod, k0, fill, rebase, handel = NULL, resid = NULL)
  .Call(C_sl_backcast_chain, as.double(prod), as.double(idx), as.double(r_mod), if (!is.null(handel)) as.integer(handel),
        if (!is.null(resid)) as.double(resid), as.integer(k0), as.integer(fill), as.double(rebase))
.sl_backcast_resid <- function(prod, r_mod, lo, hi, k0, draws = NULL)
  .Call(C_sl_backcast_resid, as.double(prod), as.double(r_mod), as.integer(lo), as.integer(hi), as.integer(k0),
        if (!is.null(draws)) as.integer(draws))

# Matrix (auch data.frame) als double-Matrix
.sl_mmat <- function(x) { x <- as.matrix(x); storage.mode(x) <- "double"; x }

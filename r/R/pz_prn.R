# Prüfzugang PRN: interne Funktionen, die nur die Tests rufen.

# ── Pruefhilfen (Plausibilitaet, Gleichlauf): Prueffunktionen in C ───────────

# Wert (grad = FALSE) bzw. list(Wert, Gradient) der Prueffunktion id an x
.sl_opt_testfn <- function(id, x, grad = FALSE)
  .Call(C_sl_opt_testfn, as.integer(id), as.double(x), as.integer(isTRUE(grad)))

# direkter C-Weg (sl_minimize) mit Prueffunktion id; Steuerwerte wie .sl_optim
.sl_minimize_test <- function(id, par, method = c("Nelder-Mead", "BFGS", "L-BFGS-B", "PBFGS", "NM"),
                              lower = -Inf, upper = Inf, control = list(), grad = FALSE) {
  method <- match.arg(method)
  m <- .sl_opt_methods[[method]]
  x0 <- as.double(par); n <- length(x0)
  ct <- .sl_opt_control(control, m, n)
  lo <- hi <- NULL
  if (m == 2L) { lo <- rep_len(as.double(lower), n); hi <- rep_len(as.double(upper), n) }
  r <- .Call(C_sl_opt_minimize_test, as.integer(id), m, x0, lo, hi, ct$ctrl, ct$parscale, as.integer(isTRUE(grad)))
  r[c("par", "value", "convergence", "iterations", "nfev", "evaluations")]
}

# numerischer Gradient der Prueffunktion id an x (Schranken wahlweise)
.sl_numgrad_test <- function(id, x, lower = NULL, upper = NULL) {
  n <- length(x)
  .Call(C_sl_numgrad_test, as.integer(id), as.double(x),
        if (is.null(lower)) NULL else rep_len(as.double(lower), n),
        if (is.null(upper)) NULL else rep_len(as.double(upper), n))
}

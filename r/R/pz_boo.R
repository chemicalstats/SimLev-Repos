# Prüfzugang BOO: interne Funktionen, die nur die Tests rufen.

#' @keywords internal
# seit 1.7.0 im Kern (boo_block_length; bis 1.6.6 hier): Politis-White mit Flat-Top-Fenster, (1, 1) bei n < 20,
# nicht endlicher oder nicht positiver Varianz bzw. g0 <= 0
.pw_block <- function(x) {
  x <- as.double(x)
  setNames(.Call(C_boo_block_length, x, length(x), 1, 0, 0, 2L), c("stationary", "circular"))
}

# Zustand als 4 Hex-Woerter (Gleichlauf, Pruefung)
.sl_state_hex <- function(stream = NULL) {
  if (is.null(stream)) { .sl_global_check(); .Call(C_sl_rng_hex, .sl_state$rng) }
  else .Call(C_sl_rng_hex, stream$state)
}

# rohe 64-Bit-Ausgaben als Hex (Testvektoren)
.sl_u64 <- function(n, stream = NULL) .sl_draw(C_sl_rng_u64, stream, as.double(n))

# ── Ziehungen (n = Anzahl) ───────────────────────────────────────────────────

.sl_runif <- function(n, min = 0, max = 1, stream = NULL)
  .sl_draw(C_sl_runif, stream, as.double(n), as.double(min), as.double(max))

.sl_rnorm <- function(n, mean = 0, sd = 1, stream = NULL)
  .sl_draw(C_sl_rnorm, stream, as.double(n), as.double(mean), as.double(sd))

.sl_rexp <- function(n, rate = 1, stream = NULL)
  .sl_draw(C_sl_rexp, stream, as.double(n), as.double(rate))

.sl_rgeom <- function(n, prob, stream = NULL)
  .sl_draw(C_sl_rgeom, stream, as.double(n), as.double(prob))

.sl_rgamma <- function(n, shape, scale = 1, stream = NULL)
  .sl_draw(C_sl_rgamma, stream, as.double(n), as.double(shape), as.double(scale))

.sl_rchisq <- function(n, df, stream = NULL)
  .sl_draw(C_sl_rchisq, stream, as.double(n), as.double(df))

# ── Verteilungen (Parameter skalar; Attribute von x bleiben wie bei pnorm usw.) ──

.sl_attr <- function(x, out) {
  a <- attributes(x)
  if (!is.null(a)) attributes(out) <- a
  out
}

.sl_pnorm <- function(q, mean = 0, sd = 1, lower.tail = TRUE)
  .sl_attr(q, .Call(C_sl_pnorm, as.double(q), as.double(mean), as.double(sd), as.logical(lower.tail)))

.sl_qnorm <- function(p, mean = 0, sd = 1, lower.tail = TRUE)
  .sl_attr(p, .Call(C_sl_qnorm, as.double(p), as.double(mean), as.double(sd), as.logical(lower.tail)))

.sl_dnorm <- function(x, mean = 0, sd = 1, log = FALSE)
  .sl_attr(x, .Call(C_sl_dnorm, as.double(x), as.double(mean), as.double(sd), as.logical(log)))

.sl_erfc <- function(x) .sl_attr(x, .Call(C_sl_erfc, as.double(x)))

.sl_lgamma <- function(x) .sl_attr(x, .Call(C_sl_lgamma, as.double(x)))

.sl_pbeta <- function(q, shape1, shape2, lower.tail = TRUE)
  .sl_attr(q, .Call(C_sl_pbeta, as.double(q), as.double(shape1), as.double(shape2), as.logical(lower.tail)))

# pt/qt seit 1.6.0 elementweise auf mehreren Threads (Kern sl_pt_mt/sl_qt_mt, Ergebnis unabhaengig davon)
.sl_pt <- function(q, df, lower.tail = TRUE)
  .sl_attr(q, .Call(C_sl_pt_mt, as.double(q), as.double(df), as.logical(lower.tail), .sl_nthreads()))

.sl_qt <- function(p, df, lower.tail = TRUE)
  .sl_attr(p, .Call(C_sl_qt_mt, as.double(p), as.double(df), as.logical(lower.tail), .sl_nthreads()))

.sl_plogis <- function(q) .sl_attr(q, .Call(C_sl_plogis, as.double(q)))

.sl_qlogis <- function(p) .sl_attr(p, .Call(C_sl_qlogis, as.double(p)))

.sl_version <- function() .Call(C_sl_version)

.sl_assign_regimes <- function(vol, thresh) .Call(C_sl_assign_regimes, as.double(vol), as.double(thresh))

.sl_estimate_trans_mat <- function(regimes, K, alpha = 0.1)
  .Call(C_sl_estimate_trans_mat, as.integer(regimes), as.integer(K), as.double(alpha))

# Prüfzugang POR: interne Funktionen, die nur die Tests rufen.

# ── Optimierung, Regression, Regime, Zeitreihen (src/b_por.cpp) ──────

.proj_box_simplex <- function(v, lo, hi) {
  .Call(C_proj_box_simplex, v, lo, hi)
}

.min_cvar_core <- function(R, alpha, lo, hi, w0, zeta0, scales, maxit) {
  .Call(C_min_cvar_core, R, alpha, lo, hi, w0, zeta0, scales, maxit)
}

# var(x, y, na.rm, use) mit dem Aufruf call in den Meldungen (von .sl_sd)
.sl_var_in <- function(x, y, na.rm, use, call) {
  if (missing(use))
    use <- if (na.rm) "na.or.complete" else "everything"
  na.method <- pmatch(use, .sl_st_use)
  if (is.na(na.method)) .sl_st_stop(gettext("invalid 'use' argument", domain = "R-stats"), call)
  if (is.data.frame(x)) x <- as.matrix(x) else if (!is.atomic(x)) .sl_st_true(FALSE, "is.atomic(x)", call)
  if (is.data.frame(y)) y <- as.matrix(y) else if (!is.atomic(y)) .sl_st_true(FALSE, "is.atomic(y)", call)
  .sl_corcov(x, y, na.method, FALSE, FALSE, call)
}

#' sd wie stats::sd (Kern sl_r_cov); Meldungen wie R mit dem inneren Aufruf von var
#' @keywords internal
#' @noRd
.sl_sd <- function(x, na.rm = FALSE) {
  v <- .sl_var_in(if (is.vector(x) || is.factor(x)) x else as.double(x), NULL, na.rm = na.rm,
                  call = quote(var(if (is.vector(x) || is.factor(x)) x else as.double(x), na.rm = na.rm)))
  v[] <- .Call(C_por_sqrt, as.numeric(v), length(v))              # Wurzel (seit 1.7.0 im Kern)
  v
}

# Namen wie diag(S): nur bei gleichen Zeilen- und Spaltennamen
.opt_diag_names <- function(S) {
  nm <- dimnames(S)
  if (is.list(nm) && !is.null(nm[[1L]]) && !is.null(nm[[2L]]) && identical(nm[[1L]], nm[[2L]])) nm[[1L]]
}

#' Risikoparitaet mit Risikobudgets (Spinu 2013, gedaempftes Newton); seit 1.7.0 im Kern (core/slc_por_pf.cpp,
#' sl_pf_risk_parity), Meldungen aus den Codes wie bis 1.6.6
#' @keywords internal
#' @noRd
.risk_parity <- function(S, b) {
  S <- .sl_dmat(S)
  o <- .Call(C_sl_pf_risk_parity, S, as.double(b))
  .rp_meld(o$warn[1L], o$warn[2L], o$code, o$msg)
  w <- o$w
  names(w) <- .opt_diag_names(S)
  w
}

#' Hierarchical Risk Parity (Lopez de Prado 2016; seit 1.6.5 Baum auf dem euklidischen Abstand der Spalten der
#' Abstandsmatrix d = sqrt((1 - rho) / 2)); seit 1.7.0 im Kern (core/slc_por_pf.cpp, sl_pf_hrp)
#' @keywords internal
#' @noRd
.hrp <- function(S) {
  N <- ncol(S); if (N == 1) return(1)
  o <- .Call(C_sl_pf_hrp, .sl_dmat(S))
  .hrp_meld(o$warn, o$code)
  o$w
}

#' Conditional Drawdown at Risk (Mittel der schlechtesten alpha-Anteile der
#' Drawdowns der kumulierten, nicht aufgezinsten Rendite; Chekhlov et al. 2005)
#' @keywords internal
#' @noRd
.cdar_hist <- function(r, alpha) {
  o <- .Call(C_por_cdar_hist, as.numeric(r), alpha, 2L)         # seit 1.7.0 im Kern (core/slc_gnu_num.h)
  if (o[2L] != 0) { C <- c(0, cumsum(r)); D <- cummax(C) - C; D <- D[-1]; stats::quantile(D, 1 - alpha, names = FALSE) }
  o[1L]
}

#' Historischer CVaR (erwarteter Verlust jenseits des VaR, positiv)
#' @keywords internal
#' @noRd
.cvar_hist <- function(r, alpha) {
  o <- .Call(C_por_cvar_hist, as.numeric(r), alpha, 2L)         # seit 1.7.0 im Kern (core/slc_gnu_num.h)
  if (o[2L] != 0) { L <- -r; stats::quantile(L, 1 - alpha, names = FALSE) }   # Meldung von quantile wie bisher
  o[1L]
}

# Genauere Renditeformeln (Beschreibung und gemeinsame Rechnung .num_kern in pz_sim.R; gleicher Ausdruck in Python
# _pz_por.py und Julia pz_por_simlev.jl)

# Einzelwerte ohne Attribute direkt (dieselbe Rechnung, weniger Aufwand je Aufruf)

#' @keywords internal
#' @noRd
.cagr_q <- function(q, yrs) {
  if (length(q) == 1L && length(yrs) == 1L && is.null(attributes(q))) .Call(C_gnu_cagr_q, as.double(c(q, yrs)), 1, 1, 0, 1)
  else .num_kern(2, q, yrs, nout = .num_n(q, yrs))
}

#' @keywords internal
#' @noRd
.pow1m <- function(x, e) {
  if (length(x) == 1L && length(e) == 1L && is.null(attributes(x))) .Call(C_gnu_pow1m, as.double(c(x, e)), 1, 1, 0, 1)
  else .num_kern(1, x, e, nout = .num_n(x, e))
}

#' @keywords internal
#' @noRd
.geo_ret <- function(x) .num_kern(4, x, nout = 1L)

#' @keywords internal
#' @noRd
.geo_ann <- function(x, yrs) .num_kern(5, x, extra = yrs, nout = 1L)

#' @keywords internal
#' @noRd
.log1mr2 <- function(r) {
  n <- length(r); o <- .num_kern(3, r, nout = n + 1L)
  if (o[n + 1L] > 0) warning(simpleWarning("NaNs produced", quote(log((1 - r) * (1 + r)))))
  o <- o[seq_len(n)]
  if (!is.null(at <- attributes(r))) attributes(o) <- at
  o
}

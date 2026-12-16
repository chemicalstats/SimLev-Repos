# Prüfzugang ABH: interne Funktionen, die nur die Tests rufen.

.cop_eval <- function(family, par, u, v, what) {
  cd <- .cop_code(family)
  .Call(C_sl_cop_eval, cd[1], cd[2], .cop_par2(par), as.numeric(u), as.numeric(v), as.integer(what), .sl_nthreads())
}

.cop_tau <- function(family, par) { cd <- .cop_code(family); .Call(C_sl_cop_tau, cd[1], cd[2], .cop_par2(par)) }

.cop_tau_par <- function(family, tau, par2 = 0) {
  cd <- .cop_code(family); .Call(C_sl_cop_tau_par, cd[1], cd[2], as.numeric(tau), .cop_par2(c(0, par2)))
}

.cop_indep_test <- function(n, tau) .Call(C_sl_cop_indep_test, as.numeric(n), as.numeric(tau))

# Auswahl im Kern (sl_cop_select): list(Matrix je Kandidat par1, par2, nll, k, aic, bic, edge, flag; best 1-basiert)
.cop_select <- function(families, u, v, criterion = "aic") {
  cd <- vapply(families, .cop_code, integer(2), USE.NAMES = FALSE)
  .Call(C_sl_cop_select, cd[1, ], cd[2, ], match(criterion, c("aic", "bic")) - 1L, as.numeric(u), as.numeric(v),
        .sl_nthreads())
}

# wie .dcc_filter: list(nll, R, ok)
.sl_dcc_filter <- function(Z, a, b, Qbar, keep)
  .Call(C_sl_dcc_filter, .sl_mmat(Z), as.double(a), as.double(b), .sl_mmat(Qbar), as.logical(keep))

# Schaetzung von (a, b) ganz in C; list(a, b, nll, convergence, par). BFGS mit analytischem
# Gradienten ohne Nelder-Mead-Vorlauf; Nelder-Mead nur als Rueckfall bei nicht endlichem Start (core/slc_abh_dcc.cpp;
# bis 1.1.0 Nelder-Mead wie dependence_dcc)
.sl_dcc_fit <- function(Z, Qbar) .Call(C_sl_dcc_fit, .sl_mmat(Z), .sl_mmat(Qbar))

# Für Tests: Ziehung der Pseudo-Beobachtungen (U, hits, drawn, flag) und Ziehreihenfolge eines Modells
.vine_sim_u <- function(fit, N, stress = NULL, seed = 1) {
  ed <- .vine_edges(fit)
  st <- if (is.null(stress)) integer(0) else match(names(stress), fit$assets)
  lo <- vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  rs <- .sl_main_stream(seed, "scenario_copula")
  r <- .sl_draw(C_sl_vine_sim, rs, ed$M, as.integer(ed$var1), as.integer(ed$var2), as.integer(ed$fam),
                as.integer(ed$rot), as.double(ed$par), as.double(N), as.integer(st), as.numeric(lo), as.numeric(hi),
                .sl_nthreads())
  names(r) <- c("U", "hits", "drawn", "flag")
  r
}

.vine_order_core <- function(fit, stress = NULL) {
  st <- if (is.null(stress)) integer(0) else match(names(stress), fit$assets)
  lo <- vapply(stress, function(b) as.numeric(b[1]), 0, USE.NAMES = FALSE)
  hi <- vapply(stress, function(b) as.numeric(b[2]), 0, USE.NAMES = FALSE)
  fit$assets[.Call(C_sl_vine_order, fit$matrix, as.integer(st), as.numeric(lo), as.numeric(hi))]
}

# ─────────────────────────────────────────────────────────────────────────────
# Copulas
# ─────────────────────────────────────────────────────────────────────────────

#' Log-Dichte einer Copula (Summe) der fünf alten Familien (Gauß, t, Clayton, Gumbel, Frank) inkl. Rotationen; seit
#' 1.7.0 im Kern (sl_cop_loglik, core/slc_abh_cop.cpp): nicht endlich oder Parameter außerhalb des Bereichs -1e10
#' @keywords internal
#' @noRd
.cop_ll <- function(family, par, u, v) {
  if (!(sub("_.*$", "", family) %in% c("gaussian", "t", "clayton", "gumbel", "frank")) || !.cop_name_ok(family))
    stop(chk_msg("m.cop_ll", family))
  cd <- .cop_code(family)
  .Call(C_sl_cop_loglik, cd[1], cd[2], .cop_par2(par), as.numeric(u), as.numeric(v), .sl_nthreads())
}

#' Tail-Koeffizienten einer Copula (unten, oben); seit 1.7.0 im Kern (sl_cop_tail)
#' @keywords internal
#' @noRd
.cop_lambda <- function(family, par) stats::setNames(.cop_tail(family, par), c("lower", "upper"))

# Kern-Auswertungen für Tests und die Vine-Copulas: what wie core/slc_abh_cop.h (0 Log-Dichte, 1 h1(u | v), 2 h2(v | u),
# 3 h1^-1, 4 h2^-1, 5 Verteilung); par Länge 1 oder 2
.cop_par2 <- function(par) { p <- c(as.numeric(par), 0, 0)[1:2]; p[is.na(p)] <- 0; p }

.cop_tail <- function(family, par) { cd <- .cop_code(family); .Call(C_sl_cop_tail, cd[1], cd[2], .cop_par2(par)) }

# Kern von tail_dependence fuer ein p auf endlichen Paaren (seit 1.6.4): je Reihe ein quantile() fuer p und
# 1 - p (dieselben Ordnungsstatistiken wie zwei Einzelaufrufe; die Quantile gehen nur in Vergleiche ein), ohne
# data.frame. Liste lower, upper, exceed_lower, exceed_upper, n_lower, n_upper.
# Seit 1.6.5 u, v Raenge (Mittel bei Bindungen) und beide Raender spiegelbildlich: unten
# Rang <= q (n + 1), oben n + 1 - Rang <= q (n + 1) (Toleranz 1e-7 gegen Rundung; Raenge sind Vielfache von 0,5);
# bis 1.6.4 oben u > 1 - q, eine Grenzbeobachtung weniger als unten. Seit 1.7.0 Teiler k = floor(q (n + 1)) (bis
# 1.6.6 n q), NA bei k = 0.
# Seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_tail mit gegebenen Raengen); hier nur die Huelle.
.tail_dep_core <- function(x, y, u, v, n, p) {
  r <- .Call(C_sl_dep_tail, as.double(x), as.double(y), as.double(u), as.double(v), as.double(n), as.double(p), 1L)$tab
  list(r[1L], r[2L], r[3L], r[4L], as.integer(r[5L]), as.integer(r[6L]))
}

#' Korrelationen je Regime fuer alle Paare (Pearson, Spearman) als Matrix
#' @keywords internal
#' @noRd
# Seit 1.7.0 im Kern (core/slc_abh_dep.cpp, sl_dep_regime_cor); hier nur die Huelle mit der Ergebnisform von vapply.
.dep_reg_cor <- function(X, reg, levels, pairs, rank = FALSE) {
  X <- as.matrix(X); storage.mode(X) <- "double"
  cd <- match(as.character(reg), as.character(levels), nomatch = 0L)
  out <- .Call(C_sl_dep_regime_cor, X, as.integer(cd), length(levels), as.integer(pairs[, 1L]), as.integer(pairs[, 2L]),
               isTRUE(rank))
  if (is.character(levels)) colnames(out) <- levels
  if (nrow(pairs) == 1L) out[1L, ] else out
}

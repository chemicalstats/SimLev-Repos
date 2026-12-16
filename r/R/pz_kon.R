# Prüfzugang KON: interne Funktionen, die nur die Tests rufen.

#' Grid-Search-Metriken (korrigierte Fassung von search_metrics aus '02 Funds Data')
#'
#' Die Prozent-Metriken des Skripts teilten den Fehler durch sich selbst
#' (x / (x + 1e-8) ~ 1) und waren daher konstant. Hier beziehen sich die
#' Fehler auf das Verhaeltnis Simulation/Produkt (relative Abweichung).
#' @keywords internal
#' @noRd
.bc_metric_table <- function(err_mat, grid) {
  # seit 1.7.0 im Kern (sl_backcast_metric_table; je Spalte a = |x ohne NA|: median, mean, mean(a^2), Wurzel, max,
  # |letzter endlicher Wert|; je Kennzahl erstes Minimum)
  b <- .sl_backcast_metric_table(matrix(as.double(err_mat), nrow(err_mat)))
  stats::setNames(as.double(grid[b]), .BC_METRIK)
}

#' Zielfunktion
#' @keywords internal
#' @noRd
.bc_objective <- function(r, win, obs, objective, horizon, loss, hybrid_weight) {
  # seit 1.7.0 im Kern (sl_backcast_obj, kompensierte Summen); hybrid: gewichtete Summe der quadrierten RMS-Fehler
  l <- if (identical(objective, "hybrid")) 1L else match(loss, .BC_LOSS)
  if (is.na(l)) return(.bc_loss(.bc_errors(r, win, obs, objective, horizon), loss))
  .sl_backcast_obj(.bc_rprob(r, win, obs, objective, horizon, l, hybrid_weight), c(0, 0, 1), integer(0))$value
}

# ── lineare Algebra ──────────────────────────────────────────────────────────

# chol(x): obere Dreiecksmatrix R mit R'R = x (gelesen wird das obere Dreieck)
.sl_chol <- function(x) {
  x <- .sl_dmat(x)
  r <- .Call(C_sl_chol, x)
  if (!is.null(dimnames(x))) dimnames(r) <- dimnames(x)
  r
}

# backsolve(r, x, upper.tri, transpose) mit k = ncol(r); Vektor bleibt Vektor
.sl_backsolve <- function(r, x, upper.tri = TRUE, transpose = FALSE) {
  r <- .sl_dmat(r)
  vec <- !is.matrix(x)
  b <- .sl_dmat(x)
  out <- .Call(C_sl_trisolve, r, b, as.logical(upper.tri), as.logical(transpose))
  if (vec) .sl_dvec(out) else { dimnames(out) <- NULL; out }
}

# solve(a, b) fuer symmetrisch positiv definites a (oberes Dreieck gelesen); ohne b die Inverse
.sl_solve_spd <- function(a, b = NULL) {
  a <- .sl_dmat(a)
  if (is.null(b)) {
    out <- .Call(C_sl_solve_spd, a, diag(1, nrow(a)))
    if (!is.null(dimnames(a))) dimnames(out) <- rev(dimnames(a))
    return(out)
  }
  vec <- !is.matrix(b)
  out <- .Call(C_sl_solve_spd, a, .sl_dmat(b))
  if (vec) .sl_dvec(out) else { dimnames(out) <- list(colnames(a), colnames(b)); out }
}

# log det a fuer symmetrisch positiv definites a (ersetzt determinant(a)$modulus)
.sl_logdet_spd <- function(a) .Call(C_sl_logdet_spd, .sl_dmat(a))

# eigen(x, symmetric = TRUE): absteigend, gelesen wird das untere Dreieck
.sl_eigen_sym <- function(x, only.values = FALSE) {
  x <- .sl_dmat(x)
  .Call(C_sl_eigen_sym, x, !isTRUE(only.values))
}

# Band-Cholesky (Pruefung): ab = (kd + 1) x n, unteres Band spaltenweise
.sl_chol_band <- function(ab, kd) .Call(C_sl_chol_band, .sl_dmat(ab), as.double(kd))

# crossprod(x, y) = t(x) %*% y; Vektoren als Spaltenmatrix
.sl_crossprod <- function(x, y = NULL) {
  X <- .sl_dmat(x)
  .Call(C_sl_crossprod, X, if (is.null(y)) X else .sl_dmat(y))   # dimnames: colnames(x), colnames(y)
}

# tcrossprod(x, y) = x %*% t(y)
.sl_tcrossprod <- function(x, y = NULL) {
  X <- .sl_dmat(x)
  .Call(C_sl_tcrossprod, X, if (is.null(y)) X else .sl_dmat(y))  # dimnames: rownames(x), rownames(y)
}

# glm(y ~ x, family = binomial()): Koeffizienten per IRLS (x mit Achsenabschnittsspalte)
.sl_logit_irls <- function(x, y, maxit = 25L, tol = 1e-8) {
  X <- .sl_dmat(x)
  res <- .Call(C_sl_logit_irls, X, .sl_dvec(y), as.double(maxit), as.double(tol))
  if (!is.null(colnames(X))) names(res$coefficients) <- colnames(X)
  res
}

# ── Stineman ─────────────────────────────────────────────────────────────────

# stinterp(x, y, xout) (skaliert); NA ausserhalb [x_1, x_n]
.sl_stineman <- function(x, y, xout) .Call(C_sl_stineman, .sl_dvec(x), .sl_dvec(y), .sl_dvec(xout))

.sl_stineman_slopes <- function(x, y, scale = TRUE)
  .Call(C_sl_stineman_slopes, .sl_dvec(x), .sl_dvec(y), as.logical(scale))

.sl_stineman_eval <- function(x, y, yp, xout)
  .Call(C_sl_stineman_eval, .sl_dvec(x), .sl_dvec(y), .sl_dvec(yp), .sl_dvec(xout))

# Filter: s2[1] = s2_init, Untergrenze 1e-14 (wie der frühere .garch_filter)
.sl_garch11_filter <- function(eps, omega, alpha, beta, gamma, s2_init)
  .Call(C_sl_garch11_filter, as.double(eps), as.double(omega), as.double(alpha), as.double(beta),
        as.double(gamma), as.double(s2_init))

# NLL an par = c(mu, omega, alpha, beta, gamma); s2_init = NULL: Stichprobenvarianz
# seit 1.6.4 nur 4 oder 5 Werte (bis 1.6.3 wiederholte R kuerzere Angaben, Python/Julia fuellten mit 0 auf)
.sl_garch11_nll <- function(e, par, gjr = FALSE, s2_init = NULL) {
  if (!length(par) %in% c(4L, 5L)) stop("garch11_nll: par muss 4 oder 5 Werte haben (mu, omega, alpha, beta[, gamma]).")
  .Call(C_sl_garch11_nll, as.double(e), as.double(rep_len(c(par, 0), 5)), as.logical(gjr),
        if (is.null(s2_init)) NaN else as.double(s2_init))
}

# GJR-NLL und analytischer Gradient an theta = c(mu, log omega, a, g, b) (Vorwaertsrekursion der
# Ableitungen von s2, wie im Fit); list(value, gradient), nicht endlich: value = Inf, gradient = NaN.
# auch sGARCH (gjr = FALSE, theta = c(mu, log omega, a, b)).
.sl_garch11_grad <- function(theta, e, gjr = TRUE, s2_init = NULL)
  .Call(C_sl_garch11_grad, as.double(e), as.double(theta), as.logical(gjr),
        if (is.null(s2_init)) NaN else as.double(s2_init))

# ML-Punktschaetzer (Fehler, wenn die Schaetzung scheitert)
.sl_garch11_fit <- function(e, gjr = FALSE) {
  f <- .Call(C_sl_garch11_fit, as.double(e), as.logical(gjr))
  c(f, list(method = "ml"))
}

# ── Verallgemeinerte Pareto-Verteilung ───────────────────────────────────────

.sl_gpd_nll <- function(x, scale, shape) .Call(C_sl_gpd_nll, as.double(x), as.double(scale), as.double(shape))

.sl_gpd_pwm <- function(x) { v <- .Call(C_sl_gpd_pwm, as.double(x)); list(scale = v[1], shape = v[2]) }

# ML der Ueberschreitungen (>= 0); list(scale, shape, loglik, convergence)
.sl_gpd_fit <- function(x) .Call(C_sl_gpd_fit, as.double(x))

.sl_backcast_metric_table <- function(err) .Call(C_sl_backcast_metric_table, err)

# ── MS-GARCH und HMM ─────────────────────────────────────────────────────────

# wie .ms_garch_filter: list(loglik, h, pred, filt, lB)
.sl_ms_garch_filter <- function(y, omega, alpha, beta, gamma, P, xi0, h1)
  .Call(C_sl_ms_garch_filter, as.double(y), as.double(omega), as.double(alpha), as.double(beta),
        as.double(gamma), as.double(P), as.double(xi0), as.double(h1))

.sl_ms_gjr <- function(model) {
  if (!is.character(model) || length(model) != 1L || is.na(model) || !model %in% c("sGARCH", "gjrGARCH"))
    stop("interner Fehler: model muss \"sGARCH\" oder \"gjrGARCH\" sein", call. = FALSE)
  model == "gjrGARCH"
}

# h1 = NULL: Stichprobenvarianz von y (im Kern)
.sl_h1 <- function(h1) if (is.null(h1)) NaN else as.double(h1)

# negative Log-Likelihood an theta (Parametrisierung wie sl_msgarch_unpack in src/slc_gmo_msgarch.cpp; nicht endlich -> Inf)
.sl_ms_garch_nll <- function(theta, y, K, model, h1 = NULL)
  .Call(C_sl_ms_garch_nll, as.double(y), as.double(theta), as.integer(K), .sl_ms_gjr(model), .sl_h1(h1))

# NLL und analytischer Gradient an theta (vorwaerts mitdifferenzierter Hamilton-Filter);
# list(value, gradient), nicht endliche Likelihood: value = Inf, gradient = NaN
.sl_ms_garch_grad <- function(theta, y, K, model, h1 = NULL)
  .Call(C_sl_ms_garch_grad, as.double(y), as.double(theta), as.integer(K), .sl_ms_gjr(model), .sl_h1(h1))

# Startpunkte wie .ms_garch_fit (Spalten: HMM-Start, falls gelungen, dann Rang-Start); all = TRUE:
# danach die uebrigen Rasterpunkte beider Familien (so rechnet .sl_ms_garch_fit; bei
# gjrGARCH 20 statt 12 Spalten)
.sl_ms_garch_starts <- function(y, K, model, h1 = NULL, all = FALSE)
  .Call(C_sl_ms_garch_starts, as.double(y), as.integer(K), .sl_ms_gjr(model), .sl_h1(h1), as.logical(all))

# BFGS von gegebenen Startpunkten (Spalten); list(par, value, convergence)
.sl_ms_garch_fitstarts <- function(y, K, model, starts, h1 = NULL)
  .Call(C_sl_ms_garch_fitstarts, as.double(y), as.integer(K), .sl_ms_gjr(model), .sl_mmat(starts), .sl_h1(h1))

# univariates Gauss-HMM wie .hmm_em(X, K, .hmm_init_rank(X, K, win, ridge), max_iter, tol, ridge)
.sl_hmm_em_univ <- function(x, K, win = 21L, max_iter = 300L, tol = 1e-7)
  .Call(C_sl_hmm_em_univ, as.double(x), as.integer(K), as.integer(win), as.integer(max_iter), as.double(tol))

.sl_rolling_vol <- function(x, window) .Call(C_sl_rolling_vol, as.double(x), as.integer(window))

#' Verlustfunktionen fuer den Fit
#' @keywords internal
#' @noRd
.bc_loss <- function(e, loss) {
  # seit 1.7.0 im Kern (sl_backcast_loss, kompensierte Summen wie die Zielfunktion)
  if (!any(is.finite(e))) return(Inf)
  k <- match(loss, .BC_LOSS)
  if (is.na(k)) stop(chk_msg("m.bc_loss", loss))
  .sl_backcast_loss(e, k)
}

.BC_LOSS <- c("rmse", "mse", "mae", "median", "max")

#' Abweichungsvektor(en) im Fit-Fenster
#' @keywords internal
#' @noRd
.bc_errors <- function(r, win, obs, objective, horizon) {
  # seit 1.7.0 im Kern (sl_backcast_obj, die eine Zielfunktion)
  e <- .sl_backcast_err(.bc_rprob(r, win, obs, objective, horizon, 1L, 0.5), c(0, 0, 1))
  if (objective == "level") return(e$level)
  if (objective == "return") return(e$ret)
  list(level = e$level, ret = e$ret)
}

# Problem der Zielfunktion aus gegebenen Modellrenditen r[win] (Basis c1 = r, ohne spread und drag)
.bc_rprob <- function(r, win, obs, objective, horizon, loss, hybrid_weight) {
  rr <- as.double(r[win]); z <- rep(0, length(rr))
  o <- if (identical(objective, "level")) 1L else if (identical(objective, "return")) 2L else 3L
  list(NULL, rr, NULL, 1, z, z, as.integer(obs$pos), as.double(obs$logp), c(o, loss, max(1L, as.integer(horizon))),
       as.double(hybrid_weight))
}

#' Datum plus k Kalendermonate, auf das Monatsende begrenzt
#'
#' Wie in [momentum_score()]: Tag des Monats bleibt, wird aber auf den letzten
#' Tag des Zielmonats begrenzt (31.01. + 1 Monat = 28.02. bzw. 29.02.,
#' 29.02. + 12 Monate = 28.02.). \code{seq.Date(by = "k months")} laeuft
#' dagegen in den Folgemonat ueber (31.01. + 1 Monat = 02.03.). Vektorisiert
#' ueber \code{x} und \code{k} (ganze Zahlen, auch negativ).
#' @keywords internal
#' @noRd
.add_months <- function(x, k)
  structure(.Call(C_sl_kal_add_months, as.vector(as.double(unclass(as.Date(x)))), as.vector(as.double(k))), class = "Date")

# seit 1.7.0: Rechenteile von backcast_fit und backcast im Kern (core/slc_kon_backcast.cpp), eine Zielfunktion fuer alle
# Suchwege. prob wie .bc_cprob; Positionen 1-basiert.
.sl_backcast_err <- function(prob, par) .Call(C_sl_backcast_err, prob, as.double(par))

.sl_backcast_loss <- function(e, loss) .Call(C_sl_backcast_loss, as.double(e), as.integer(loss))

.sl_hmm_viterbi <- function(lB, lA, lp0) .Call(C_sl_hmm_viterbi, .sl_mmat(lB), .sl_mmat(lA), as.double(lp0))

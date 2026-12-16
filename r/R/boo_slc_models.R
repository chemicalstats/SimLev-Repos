# Huellen der Modelle der C-Bibliothek slc (SimLev core) (Teil).
#
#   .sl_fit_garch11(e, gjr, quiet)  wie .fit_garch11 (Methode "ml" statt "rugarch"/"optim")
#   .sl_ms_garch_fit(y, K, model, cores = 1)   wie .ms_garch_fit (ganz in C; cores Threads)
#   .sl_boot_*(..., stream)         wie .boot_* mit Zug aus einem SimLev-Strom
#
# Diese Datei enthaelt: .sl_garch_methods, .sl_mmat(), .sl_threads(), .sl_boot_idx_iid(), .sl_boot_idx_block(),
#   .sl_boot_idx_stationary(), .sl_boot_idx_regime(), .sl_boot_idx_tails(), .sl_boot_wild(), .sl_boot_reset(),
#   .sl_boot_evt(), .sl_boot_cross(), .sl_boot_garch(), .sl_boot_ms_garch().
# .Call-Huellen: src/b_boo.cpp (C_sl_boot_evt, C_sl_boot_garch, C_sl_boot_idx_block, C_sl_boot_idx_iid,
#   C_sl_boot_idx_regime, C_sl_boot_idx_stationary, C_sl_boot_idx_tails, C_sl_boot_ms_garch, C_sl_boot_reset,
#   C_sl_boot_wild); src/b_gmo.cpp (C_sl_garch11_estimate, C_sl_ms_garch_estimate), registriert in src/init.cpp;
#   Rechnung in slc_boo_boot.cpp, slc_gmo_garch.cpp, slc_gmo_msgarch.cpp, slc_models.h (Kopien von core/).

# ── GARCH(1,1) / GJR-GARCH(1,1) ──────────────────────────────────────────────

# seit 1.7.0 Code 3: Randloesung der ML-Schaetzung, Rueckfall auf konstante Schwankung (Label "konstant", mit Hinweis)
.sl_garch_methods <- c("konstant", "ml", "momente", "konstant")

#' GARCH(1,1) / GJR-GARCH(1,1) wie .fit_garch11 mit der C-Bibliothek slc (ML -> Momente)
#' @keywords internal
#' @noRd
.sl_fit_garch11 <- function(e, gjr = FALSE, quiet = FALSE, raw = FALSE) {
  f <- .Call(C_sl_garch11_estimate, as.double(e), as.logical(gjr), as.logical(raw))
  method <- .sl_garch_methods[f$method + 1L]
  if (f$method == 3L) message(chk_msg("m.garch_rand"))
  # seit 1.7.0 mit persistence = 0 (bis 1.6.6 fehlte das Feld: Rohfehler "argument is of length zero" im Bootstrap)
  if (method == "konstant")
    return(list(mu = f$mu, omega = f$omega, alpha = 0, beta = 0, gamma = 0, s2 = f$s2, z = f$z,
                method = "konstant", persistence = 0, s2_init = f$s2_init, warn = f$warn, lv_ratio = f$lv_ratio))
  if (method == "momente" && !quiet) warning(chk_msg("m.garch_momente"), call. = FALSE)
  list(mu = f$mu, omega = f$omega, alpha = f$alpha, beta = f$beta, gamma = f$gamma, s2 = f$s2, z = f$z,
       method = method, persistence = f$persistence, s2_init = f$s2_init, warn = f$warn, lv_ratio = f$lv_ratio)
}

# ── DCC(1,1) ─────────────────────────────────────────────────────────────────

# Matrix (auch data.frame) als double-Matrix
.sl_mmat <- function(x) { x <- as.matrix(x); storage.mode(x) <- "double"; x }

#' MS-GARCH-Modell wie .ms_garch_fit, ganz in C (Starts, BFGS, Sortierung, Viterbi); BFGS laeuft von
#' allen Rasterpunkten der beiden Startfamilien (die zwei bisherigen zuerst; sGARCH 12, gjrGARCH
#' 20), mit analytischem Gradienten; die Starts auf bis zu \code{cores} Threads verteilt
#' (Ergebnis unabhaengig davon; ungueltig oder < 1: 1)
#' @keywords internal
#' @noRd
.sl_ms_garch_fit <- function(y, K, model, cores = 1L) {
  .ms_garch_check(K, model)
  .Call(C_sl_ms_garch_estimate, as.double(y), as.integer(K), model == "gjrGARCH", .sl_threads(cores))
}

# Zahl der Threads aus cores (wie bootstrap(): ganze Zahl; NA, ungueltig oder < 1 -> 1; seit 1.6.4 "auto": Kern-Threads
# wie ausserhalb paralleler Einheiten, .sl_auto_threads)
.sl_threads <- function(cores) {
  if (identical(cores, "auto")) return(.sl_auto_threads())
  nt <- suppressWarnings(as.integer(cores[1L]))
  if (length(nt) != 1L || is.na(nt) || nt < 1L) 1L else nt
}

# ── Bootstrap-Kerne (Zufall aus stream bzw. dem globalen Zustand) ──

.sl_boot_idx_iid <- function(n_src, n_out, stream = NULL)
  .sl_draw(C_sl_boot_idx_iid, stream, as.integer(n_src), as.integer(n_out))

.sl_boot_idx_block <- function(n_src, n_out, block_length, circular, stream = NULL)
  .sl_draw(C_sl_boot_idx_block, stream, as.integer(n_src), as.integer(n_out), as.integer(block_length),
           as.logical(circular))

.sl_boot_idx_stationary <- function(n_src, n_out, L, stream = NULL)
  .sl_draw(C_sl_boot_idx_stationary, stream, as.integer(n_src), as.integer(n_out), as.double(L))

.sl_boot_idx_regime <- function(regimes, trans, n_out, stream = NULL)
  .sl_draw(C_sl_boot_idx_regime, stream, as.integer(regimes), .sl_mmat(trans), as.integer(n_out))

.sl_boot_idx_tails <- function(n_out, p_l, p_r, bulk_idx, left_idx, right_idx, stream = NULL)
  .sl_draw(C_sl_boot_idx_tails, stream, as.integer(n_out), as.double(p_l), as.double(p_r),
           as.integer(bulk_idx), as.integer(left_idx), as.integer(right_idx))

.sl_boot_wild <- function(returns, type, stream = NULL)
  .sl_draw(C_sl_boot_wild, stream, .sl_mmat(returns), as.integer(type))

.sl_boot_reset <- function(returns, p_break, stream = NULL)
  .sl_draw(C_sl_boot_reset, stream, .sl_mmat(returns), as.double(p_break))

.sl_boot_evt <- function(returns, base, n_out, p_l, thresh_l, scale_l, shape_l, pool_l,
                         p_r, thresh_r, scale_r, shape_r, pool_r, bulk_idx, stream = NULL, joint = FALSE)
  .sl_draw(C_sl_boot_evt, stream, .sl_mmat(returns), as.integer(base), isTRUE(joint), as.integer(n_out),
           as.double(c(p_l, thresh_l, scale_l, shape_l)), as.integer(pool_l),
           as.double(c(p_r, thresh_r, scale_r, shape_r)), as.integer(pool_r), as.integer(bulk_idx))

.sl_boot_cross <- function(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross)
  list(as.integer(cross_cols), as.double(cmu), as.double(com), as.double(cal), as.double(cbe),
       as.integer(as.logical(cratio)), as.double(cs2),
       if (length(cross_cols)) .sl_mmat(z_cross) else matrix(0, 0, 0))

.sl_boot_garch <- function(n_out, base, k, mu, omega, alpha, beta, gamma, s2_init, z_base, valid,
                           cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross, stream = NULL)
  .sl_draw(C_sl_boot_garch, stream, as.integer(n_out), as.integer(base), as.integer(k),
           as.double(c(mu, omega, alpha, beta, gamma, s2_init)), as.double(z_base), as.integer(valid),
           .sl_boot_cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross))

# seit 1.7.1: h_start (K x K, Start der Varianzpfade je Start-Regime; NULL = stationaerer Zustand des Modells wie bis
# 1.7.0) und vref (Stichprobenvarianz; 0 = ohne Pruefung); Ergebnis zusaetzlich hoch (mittlere Varianz des Pfads ueber
# dem 4-Fachen von vref)
.sl_boot_ms_garch <- function(n_out, base, k, K, mu, omega, alpha, beta, gamma, phi, lambda,
                              trans, delta, unc_var, stat_prob, pools, z_base, cross_cols,
                              cmu, com, cal, cbe, cratio, cs2, z_cross, h_start = NULL, vref = 0, stream = NULL) {
  pools <- lapply(pools, as.integer)
  if (length(pools) != K) stop("interner Fehler: pools muss K Eintraege haben", call. = FALSE)
  off <- as.integer(c(0L, cumsum(lengths(pools))))
  m <- list(as.double(mu), as.double(omega), as.double(alpha), as.double(beta), as.double(gamma),
            as.double(phi), as.double(lambda), .sl_mmat(trans), .sl_mmat(delta), as.double(unc_var),
            as.double(stat_prob), if (is.null(h_start)) double(0) else as.double(h_start), as.double(vref))
  .sl_draw(C_sl_boot_ms_garch, stream, as.integer(n_out), as.integer(base), as.integer(k), m, off,
           as.integer(unlist(pools)), as.double(z_base),
           .sl_boot_cross(cross_cols, cmu, com, cal, cbe, cratio, cs2, z_cross))
}

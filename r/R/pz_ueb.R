# Prüfzugang UEB: interne Funktionen, die nur die Tests rufen.

#' PSR ohne Pruefung (fuer sharpe_deflated)
#' @keywords internal
#' @noRd
# (seit 1.7.0 im Kern, ueb_sharpe_psr: endliche Werte, Momente, max(Nenner, 1e-12), pnorm)
.of_psr <- function(r, benchmark, ppy) .Call(C_ueb_sharpe_psr, as.numeric(r), benchmark, ppy, 1, 2L)[1L]

# Hilfen seit 1.6.5: Vergleich mit Toleranz (Regel wie .near_eq in ent_sensitivity.R:
# |a - b| <= 1e-12 * max(1, |a|, |b|)), Auswahl des ersten Punkts am Hoechstwert, Rang mit Toleranz
# (die Walk-Forward-Korrelation rechnet seit 1.7.0 der Kern, wf_windows)
# (seit 1.7.0 beide im Kern, por_rank_tol; Index 0 = NA, -1 = kein Wert)
.of_which_max_tol <- function(v) {
  i <- .Call(C_por_rank_tol, as.numeric(v), 0, 1e-12, 2L)[2L]
  if (i < 0) integer(0) else if (i == 0) NA_integer_ else as.integer(i)
}

# Rang des Punkts j unter den Werten v (ohne NA) als Anteil (Rang - 0.5) / Anzahl; Gleichstand = |Differenz| nach
# .near_eq, mittlerer Rang. NA, wenn v[j] NA ist.
.of_rank_tol <- function(v, j) .Call(C_por_rank_tol, as.numeric(v), j, 1e-12, 2L)[1L]

# p.adjust(p, method, n = M) fuer p ohne NA, ohne die bis 1.6.4 mit p = 1 aufgefuellten Tests:
# Bonferroni min(1, M p), Holm cummax((M - i + 1) p_(i)), BY cummin(q M / i p_(i)) von oben mit
# q = sum(1 / (1:M)) aus dem Kern (ohne Vektor); Bit fuer Bit wie stats::p.adjust ueber die aufgefuellten Werte
# (seit 1.7.0 im Kern, por_p_adjust)
.of_p_adjust <- function(p, method, M)
  .Call(C_por_p_adjust, as.numeric(p), M, match(method, c("bonferroni", "holm", "BY")), 0, length(p))

# dasselbe im Log-Massstab (fuer unterlaufende p): log der angepassten p-Werte, hoechstens 0
.of_p_adjust_log <- function(lp, method, M)
  .Call(C_por_p_adjust, as.numeric(lp), M, match(method, c("bonferroni", "holm", "BY")), 1, length(lp))

#' Kennzahl aus Summen-Statistiken (spaltenweise, auch Matrizen). s2 und c1
#' sind Quadratsumme und Summe der um einen festen Wert je Spalte verschobenen
#' Renditen (Varianz ist verschiebungsinvariant); mit dem Spaltenmittel als
#' Verschiebung entfaellt die Ausloeschung in s2 - c1^2 / n.
#' @keywords internal
#' @noRd
# Seit 1.6.5: Sharpe bzw. Sortino ohne Schwankung (Standardabweichung bzw.
# Abwaertsschwankung <= 1e-10 je Periode, Schwelle von .of_drop_flat) ist NA (bis 1.6.4 m / sqrt(1e-300), ~1e146).
# Seit 1.7.0 rechnet der Kern (ueb_col_metric, ueb_of_metric, dieselbe Kennzahlfunktion wie overfit_pbo); hier bleibt die Auswahl
# der benoetigten Summen (nur diese werden ausgewertet).
.of_metric <- function(n, s1, s2, sdn, sl, metric, c1 = s1) {
  a <- switch(metric,
    sharpe = list(0, s2, c1),
    sortino = list(1, sdn, NULL),
    geometric = list(2, sl, NULL),
    mean = list(3, NULL, NULL),
    stop(chk_msg("b2b.m_flat_na")))
  m1 <- length(s1); m2 <- length(a[[2L]]); m3 <- length(a[[3L]])
  L <- switch(a[[1L]] + 1, if (m2 && m3) max(m2, m3) else 0L, m2, m2, m1)
  o <- .Call(C_ueb_of_metric, as.numeric(c(s1, a[[2L]], a[[3L]])), n, m1, m2, m3, a[[1L]], L + 1)
  o <- .of_metric_lgl(o, L)
  nm <- names(if (a[[1L]] == 3) s1 else a[[2L]])
  if (length(nm) == L) names(o) <- nm
  o
}

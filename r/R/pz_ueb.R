# Prüfzugang UEB: interne Funktionen, die nur die Tests rufen.

#' PSR ohne Pruefung (fuer sharpe_deflated)
#' @keywords internal
#' @noRd
# (seit 1.7.0 im Kern, research_vec op 14: endliche Werte, Momente, max(Nenner, 1e-12), pnorm)
.of_psr <- function(r, benchmark, ppy) .research_vec(14L, r, c(benchmark, ppy, 1), 2L)[1L]

# Hilfen seit 1.6.5: Vergleich mit Toleranz (Regel wie .near_eq in ent_sensitivity.R:
# |a - b| <= 1e-12 * max(1, |a|, |b|)), Auswahl des ersten Punkts am Hoechstwert, Rang mit Toleranz
# (die Walk-Forward-Korrelation rechnet seit 1.7.0 der Kern, wf_windows)
# (seit 1.7.0 beide im Kern, research_vec op 20; Index 0 = NA, -1 = kein Wert)
.of_which_max_tol <- function(v) {
  i <- .research_vec(20L, v, c(0, 1e-12), 2L)[2L]
  if (i < 0) integer(0) else if (i == 0) NA_integer_ else as.integer(i)
}

# Rang des Punkts j unter den Werten v (ohne NA) als Anteil (Rang - 0.5) / Anzahl; Gleichstand = |Differenz| nach
# .near_eq, mittlerer Rang. NA, wenn v[j] NA ist.
.of_rank_tol <- function(v, j) .research_vec(20L, v, c(j, 1e-12), 2L)[1L]

# p.adjust(p, method, n = M) fuer p ohne NA, ohne die bis 1.6.4 mit p = 1 aufgefuellten Tests:
# Bonferroni min(1, M p), Holm cummax((M - i + 1) p_(i)), BY cummin(q M / i p_(i)) von oben mit
# q = sum(1 / (1:M)) aus dem Kern (ohne Vektor); Bit fuer Bit wie stats::p.adjust ueber die aufgefuellten Werte
# (seit 1.7.0 im Kern, research_vec op 19)
.of_p_adjust <- function(p, method, M)
  .research_vec(19L, p, c(M, match(method, c("bonferroni", "holm", "BY")), 0), length(p))

# dasselbe im Log-Massstab (fuer unterlaufende p): log der angepassten p-Werte, hoechstens 0
.of_p_adjust_log <- function(lp, method, M)
  .research_vec(19L, lp, c(M, match(method, c("bonferroni", "holm", "BY")), 1), length(lp))

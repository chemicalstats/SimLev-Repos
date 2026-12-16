# =============================================================================
#  por_planning.R  —  Renditeannahmen, Laender-Bootstrap und Zielplanung
# -----------------------------------------------------------------------------
#  portfolio_returns()    Periodenrenditen von Kandidaten-Portfolios
#
# .Call-Huellen: src/b_gre.cpp (C_sl_ret_portfolio), registriert in src/init.cpp; Rechnung in slc_gre_ret.cpp,
#   slc_gre_ret.h (Kopien von core/).
# =============================================================================


#' Periodenrenditen von Kandidaten-Portfolios
#'
#' Berechnet aus Kursreihen die Brutto-Periodenrenditen mehrerer
#' Kandidaten-Portfolios mit festen Gewichten (Rebalancing auf die Gewichte zu
#' Beginn jeder Periode). Eingabe ist ein data.frame mit Spalte \code{date}
#' (Klasse Date) und Kursspalten (Niveaus, keine Renditen); Periodenwerte
#' sind die Kurse am letzten Datum jeder Kalenderperiode (fehlende Kurse
#' werden fortgeschrieben, eine unvollstaendige letzte Periode zaehlt mit).
#' Das Ergebnis dient als Szenario-Stichprobe fuer [planning_goal()].
#'
#' @param data data.frame mit Spalte \code{date} und allen in
#'   \code{candidates} genannten Kursspalten (Niveaus).
#'   Die Spalte \code{date} darf kein NA enthalten; unsortierte Zeilen werden (seit 1.7.0) mit Hinweis aufsteigend sortiert.
#' @param candidates Liste von benannten Gewichtsvektoren (Namen =
#'   Kursspalten; je Kandidat auf Summe 1 normiert), z. B. aus
#'   \code{lapply(seq(0, 1, 0.1), function(a) c(aktien = a, anleihen = 1 - a))}.
#'   Die Listennamen werden Spaltennamen des Ergebnisses; ohne Namen
#'   \code{"P1"}, \code{"P2"}, ...
#'   Gewichte endlich mit Summe > 0 (einzelne negative Gewichte erlaubt).
#' @param frequency Periodenlaenge und Rebalancing-Rhythmus: \code{"year"}
#'   (Standard), \code{"quarter"} oder \code{"month"}.
#' @return Numerische Matrix Perioden x Kandidaten mit Brutto-Renditen (z. B.
#'   1.05 = +5 %); nur Perioden, in denen alle beteiligten Kursspalten Werte
#'   haben.
#' @seealso [planning_goal()], [bootstrap_pooled()]
#' @examples
#' set.seed(1)
#' n <- 10 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.002))
#' cand <- lapply(c(a20 = 0.2, a60 = 0.6, a100 = 1),
#'                function(a) c(aktien = a, anleihen = 1 - a))
#' round(portfolio_returns(d, cand), 3)
#' @export
portfolio_returns <- function(data, candidates, frequency = c("year", "quarter", "month")) {
  fn <- "portfolio_returns"
  .e3_choice(frequency, c("year", "quarter", "month"), fn, "frequency")   # Pruefung (Meldung auswahl)
  frequency <- match.arg(frequency)
  # Eingaben vor der Rechnung pruefen (seit 1.6.4): Tabelle; Kandidaten als benannte Gewichtsvektoren mit endlichen
  # Werten und positiver Summe (einzelne negative Gewichte bleiben erlaubt); Spalten vorhanden und numerisch
  chk_df(data, fn, "data")
  ok <- is.list(candidates) && !is.data.frame(candidates) && length(candidates) > 0L &&
    all(vapply(candidates, function(w) is.numeric(w) && length(w) >= 1L && !is.null(names(w)) && !anyNA(names(w)) &&
                 all(nzchar(names(w))), TRUE))
  if (!ok) chk_stop("e3.kandidaten", fn)
  cnm <- names(candidates) %||% paste0("P", seq_along(candidates))
  for (i in seq_along(candidates)) {
    w <- candidates[[i]]
    if (any(!is.finite(w)) || sum(w) <= 0) chk_stop("e3.kandidat_summe", fn, cnm[i])
  }
  a <- unique(unlist(lapply(candidates, names)))
  chk_cols(data, c("date", a), fn)
  for (k in a) .e3_numcol(data, k, fn)
  .e3_datecol(data, fn)
  G <- .period_gross(data, a, frequency, fn)
  # seit 1.7.0 im Kern (sl_ret_portfolio): je Kandidat G[, names(w)] %m% (w / sum(w))
  M <- .Call(C_sl_ret_portfolio, G, unname(vapply(candidates, length, 0L)),
             match(unlist(lapply(candidates, names), use.names = FALSE), a),
             as.double(unlist(lapply(candidates, unname), use.names = FALSE)))
  colnames(M) <- names(candidates) %||% paste0("P", seq_along(candidates))
  M
}

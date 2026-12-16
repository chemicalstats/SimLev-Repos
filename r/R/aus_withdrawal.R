# =============================================================================
#  aus_withdrawal.R  —  Entnahme-Simulationen (Ruhestand / Decumulation)
# -----------------------------------------------------------------------------
#  result_index()           zeitgewichteter Wertindex eines simulation()-Ergebnisses
# =============================================================================


#' Zeitgewichteter Wertindex eines Simulationsergebnisses
#'
#' Bildet aus einem \code{SimLevResult} den um Ein- und Auszahlungen bereinigten
#' Wertindex (Basis der TTWROR). Damit laesst sich jedes gespeicherte
#' Ergebnis von [simulation()] als Renditequelle fuer
#' [withdrawal_simulation()] verwenden. Verwendet wird der von
#' [simulation()] gespeicherte Index \code{twr_index}: an Tagen ohne
#' Zahlung \eqn{I_t = I_{t-1} W_t / W_{t-1}}; an Tagen mit Zahlung wird der
#' Vortagesbestand zum Schlusskurs vor der Zahlung bewertet (siehe
#' [simulation()], Abschnitt Kennzahlen), sodass die Zahlung die Rendite
#' nicht verzerrt. \eqn{W_t} ist der Depotwert. Fuer aeltere Ergebnisse
#' ohne \code{twr_index} gilt \eqn{I_t = I_{t-1} (W_t - F_t) / W_{t-1}}
#' mit \eqn{F_t} = Summe der Ein- und Auszahlungen aller Assets am Tag
#' \eqn{t}; nicht endliche Tagesfaktoren (z. B. bei Depotwert 0) werden
#' dabei als 1 gesetzt.
#'
#' @param x Objekt der Klasse \code{SimLevResult} (Ergebnis von
#'   [simulation()]).
#' @param base Startwert des Index (einzelne endliche Zahl > 0, Standard 100).
#' @return data.frame mit einer Zeile je Simulationstag und den Spalten
#'   \code{date} (Date), \code{value} (Index, beginnt bei \code{base}),
#'   \code{worth} (Depotwert) und \code{flows} (Summe der Ein-/Auszahlungen
#'   je Tag, Geldbetrag).
#' @seealso [withdrawal_cohorts()], [withdrawal_paths()],
#'   [withdrawal_simulation()]
#' @examples
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 400),
#'                 ETF = 100 * cumprod(1 + rnorm(400, 3e-4, 0.01)))
#' res <- simulation(d, create_strategy(ETF = asset_config("etf", "bnh")), dca = dca_plan(value = 100, span = 1))
#' head(result_index(res))
#' @export
result_index <- function(x, base = 100) {
  if (!inherits(x, "SimLevResult")) chk_stop("klasse", "result_index", "x", "simulation()")
  chk_num1(base, "result_index", "base", lo = 0, lo_open = TRUE)   # Startwert des Index (seit 1.6.4 geprueft)
  w <- as.numeric(x$worth); n <- length(w)
  # seit 1.6.5: ein Tag mit mehreren Assets ergibt einen Vektor je Asset; Summe wie bei mehreren Tagen
  # (bis 1.6.4 eine Zeile je Asset)
  fl <- vapply(x$report, function(a) as.numeric(a$flows), numeric(n))
  tw <- if (length(x$twr_index) == n) as.numeric(x$twr_index) else numeric(0)   # zeitgewichteter Index der Engine
  # seit 1.7.0 im Kern (research_vec op 37): Summe der Zahlungen je Tag, Index der Engine bzw. bei aelteren Ergebnissen
  # ohne twr_index Zahlung zum Tagesende (ohne Kaufkosten exakt), base * Index
  o <- .research_vec(37L, c(w, fl, tw), c(n, length(fl) %/% max(n, 1L), length(tw), 0, base), 2 * n)
  data.frame(date = as.Date(x$dates), value = o[seq_len(n)], worth = w, flows = o[n + seq_len(n)])
}

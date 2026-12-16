# =============================================================================
#  ent_bootstrap.R  —  Bootstrap-Pfade fuer Indizes, Hebelprodukte und Signale
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .keep_count()
#   .wquantile()
#   .wmean()  weighted.mean(x, w, na.rm) (stats); seit 1.7.0 im Kern (ent_wmean)
#   .q_names()
#   .check_probs()
# =============================================================================



#' Anzahl behaltener Pfade aus keep_paths
#'
#' Zweck: gemeinsame Pruefung von keep_paths in bootstrap_study() und withdrawal_simulation(): TRUE = alle
#' Pfade, FALSE oder 0 = keine, ganze Zahl k >= 1 = die ersten k Pfade; k > n still alle.
#' Eingabe: x (keep_paths), n (Anzahl Pfade; Inf, wenn noch unbekannt), who (Aufrufer fuer die Meldung).
#' Ausgabe: Anzahl in 0..n (Zahl). Fehler bei NA, Text, Vektor, negativen oder nicht ganzen Zahlen (seit 1.6.4 ohne
#' den Eingabewert in der Meldung).
#' @keywords internal
#' @noRd
.keep_count <- function(x, n, who) {
  if (is.logical(x) && length(x) == 1L && !is.na(x)) return(if (x) n else 0)
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) || x < 0 || x != round(x))
    chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
  min(as.numeric(x), n)
}

#' Gewichtete Quantile (gewichteter Typ 7)
#'
#' Gewichtete Version von Typ 7 nach Hyndman & Fan (1996) in der Form von
#' Akinshin (2023): Jeder sortierte Wert \eqn{x_{(i)}} belegt auf (0, 1) das
#' Intervall \eqn{[S_{i-1}, S_i]} der normierten kumulierten Gewichte; das
#' Quantil ist \eqn{\sum_i x_{(i)} (F(S_i) - F(S_{i-1}))} mit \eqn{F} der
#' Verteilungsfunktion der Gleichverteilung auf
#' \eqn{[(h - 1) / n^*, h / n^*]}, \eqn{h = (n^* - 1) p + 1} und der
#' Kish-Stichprobengroesse \eqn{n^* = (\sum w)^2 / \sum w^2}. Bei gleichen
#' Gewichten ist \eqn{n^* = n}, das Fenster deckt genau die Werte
#' \eqn{\lfloor h \rfloor} und \eqn{\lfloor h \rfloor + 1} mit den
#' Anteilen von Typ 7 ab - das Verfahren ist dann Typ 7 und haengt stetig von
#' den Gewichten ab (kein Wechsel des Verfahrens bei fast gleichen
#' Gewichten). Exakt gleiche Gewichte rechnen ueber
#' [stats::quantile()] (Typ 7, bitgleich). Das Ergebnis ist ein gewichtetes
#' Mittel benachbarter Werte und liegt immer zwischen Minimum und Maximum.
#' Nicht endliche Werte bzw. Gewichte entfallen; Gewichte 0 tragen nicht bei.
#' @references Hyndman, R. J. & Fan, Y. (1996), Sample quantiles in
#'   statistical packages, The American Statistician 50(4); Akinshin, A.
#'   (2023), Weighted quantile estimators, arXiv:2304.07265.
#' @keywords internal
#' @noRd
.wquantile <- function(x, w, probs) {
  # seit 1.7.0 im Kern (ent_wquantile; bis 1.6.6 hier); Rohwarnung und Rohfehler von R aus den Merkern
  np <- length(probs)
  r <- .Call(C_ent_wquantile, as.numeric(c(as.double(x), as.double(w), as.double(probs))), length(x), length(w), np,
             np + 2L)
  .wq_meldung(r[np + 1L], r[np + 2L])
  r[seq_len(np)]
}
# weighted.mean(x, w, na.rm) (stats); seit 1.7.0 im Kern (ent_wmean)
.wmean <- function(x, w, na.rm = FALSE) {
  if (length(w) != length(x)) stop("'x' and 'w' must have the same length")
  .Call(C_ent_wmean, as.numeric(c(as.double(x), as.double(w))), length(x), isTRUE(na.rm), 1L)
}

# Spaltennamen der Quantile (seit 1.6.5): ganze Prozente wie bisher "q05", sonst mit so
# vielen Nachkommastellen wie noetig ("q02.5", "q97.5", "q00.5"); bis 1.6.4 gerundet (2.5 % -> "q02", doppelte Namen)
.q_names <- function(probs) vapply(100 * probs, function(p) {
  if (abs(p - round(p)) < 1e-8) return(sprintf("q%02d", as.integer(round(p))))
  d <- 1L
  while (d < 8L && abs(p - round(p, d)) >= 1e-8) d <- d + 1L
  sprintf(paste0("q%0", d + 3L, ".", d, "f"), p)
}, "")
# probs der Zusammenfassungen: Zahlen von 0 bis 1 ohne NA (seit 1.6.5 vorab; bis 1.6.4 Rohfehler), doppelte einmal
.check_probs <- function(probs, fn) {
  if (!is.numeric(probs) || is.factor(probs) || !length(probs) || anyNA(probs) || any(probs < 0 | probs > 1))
    chk_stop("b1.probs", fn)
  unique(as.numeric(probs))
}

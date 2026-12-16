# Prüfzugang IND: interne Funktionen, die nur die Tests rufen.

#' Newey-West-Kovarianz (Bartlett-Kern)
#' @keywords internal
#' @noRd
# (seit 1.7.0 im Kern, ind_hac_cov; Standard-Lag floor(4 (T/100)^(2/9)); ab trunc(lag) >= T der Abbruch wie bisher)
.hac_cov <- function(Y, lag = NULL) {
  Y <- .sl_dmat(Y); k <- ncol(Y)
  if (!is.null(lag)) invisible(seq_len(lag))
  o <- .Call(C_ind_hac_cov, as.numeric(Y), nrow(Y), k, lag %||% NA, k * k + 1)
  if (o[k * k + 1L] == 1) stop(simpleError("subscript out of bounds", quote(Yc[(l + 1):Tn, , drop = FALSE])))
  S <- matrix(o[seq_len(k * k)], k, k)
  if (!is.null(cn <- colnames(Y))) dimnames(S) <- list(cn, cn)
  S
}

# Nur fuer Proben und Gleichlauf (keine Paketfunktion): Handelstage und ppy einer Spalte direkt aus dem Kern
# (mode: "vektor", "auto", "filled", "all"; day Tagesnummern oder NULL; seit 1.7.0 regel: "keine", "wert", "positiv").
# Zaehler wie bis 1.6.6 die ersten fuenf (ohne die Zeilen ohne Wert)
# Die laufende Probe des Treibers (.ind_probe, Familie 0) ist seit 1.6.6 entfernt; kein Test nutzte sie
.ind_mask <- function(x, filled = NULL, day = NULL, mode = "auto", regel = "keine") {
  r <- .Call(C_gka_mask, as.numeric(x), filled, if (is.null(day)) NULL else as.numeric(day), .IND_MASK[[mode]],
             .HANDEL[[regel]])
  r$counts <- r$counts[1:5]
  r
}

#' Rollierender Mittelwert (Fenster n, inklusive aktueller Zeile; NA nur fuer
#' Fenster, die einen fehlenden Wert enthalten)
#' @keywords internal
#' @noRd
.roll_mean <- function(x, n) .roll_mean_core(as.numeric(x), as.integer(n))   # Kern in C++ (kompensierte Summe)

#' Rollierende Varianz/Kovarianz (Populationsform, Zwei-Pass in C++)
#' @keywords internal
#' @noRd
.roll_var <- function(x, n) { x <- as.numeric(x); .roll_cov_core(x, x, as.integer(n)) }

#' Rollierende Kovarianz (Populationsform, Zwei-Pass in C++)
#' @keywords internal
#' @noRd
.roll_cov <- function(x, y, n) .roll_cov_core(as.numeric(x), as.numeric(y), as.integer(n))

#' Exponentieller gleitender Durchschnitt (Start mit SMA der ersten n Werte)
#' @keywords internal
#' @noRd
# seit 1.6.5: fuehrende NA werden uebersprungen (Start mit dem SMA der ersten n
# vorhandenen Werte; bis 1.6.4 schaltete ein fehlender erster Kurs das Signal fuer die ganze Reihe ab); seit 1.7.0 im
# Kern (ind_sig_ema)
.ema <- function(x, n) .Call(C_ind_sig_ema, as.double(x), as.integer(n), 1, length(x))

#' Signale um k Zeilen verzoegern und NA bereinigen
#' @keywords internal
#' @noRd
# seit 1.6.4: lag >= Laenge ergibt nur FALSE (bis 1.6.3 R-Fehler, Python falsche Laenge); seit 1.7.0 im Kern
# (sl_sig_run, core/slc_ind_sig.cpp)
.sig_out <- function(buy, sell, lag = 0L)
  .Call(C_sl_sig_run, NULL, as.logical(buy), as.logical(sell), max(0L, as.integer(lag)), 0)

.roll_mean_core <- function(x, n) {
  .Call(C_roll_mean_core, x, n)
}

.roll_cov_core <- function(x, y, n) {
  .Call(C_roll_cov_core, x, y, n)
}

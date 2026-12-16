# =============================================================================
#  ind_tactical.R  —  Taktische Allokation ueber zeitvariable Zielgewichte
# -----------------------------------------------------------------------------
#    signal_state()       Kauf-/Verkaufssignale -> dauerhafter Zustand
#    momentum_score()     Momentum-Score je Anlage
#  Ausfuehrung:
#
# Diese Datei enthaelt:
#   .e5_signal()
#   .rot_vol()
#   .tac_handel()
# .Call-Huellen: src/b_gka.cpp (C_gka_mask); src/b_ind.cpp (C_ind_rotvol, C_sl_mom_score, C_sl_sig_state),
#   registriert in src/init.cpp; Rechnung in slc_ind_prep.cpp, slc_ind_prep.h, slc_ind_sig.cpp, slk_gka_handel.h,
#   slk_ind_signal.h (Kopien von core/).
# =============================================================================


# Signal list(buy, sell): Liste mit buy und sell, je logisch oder 0/1 (NA erlaubt), gleich lang (seit 1.6.4;
# bis 1.6.3 recycelte R ungleiche Laengen, initial als Vektor verdoppelte das Ergebnis)
.e5_signal <- function(signal, fn, i = NULL) {
  ok1 <- function(v) (is.logical(v) || (is.numeric(v) && !is.factor(v) && all(is.na(v) | v == 0 | v == 1))) &&
    is.null(dim(v))
  ok <- is.list(signal) && !is.data.frame(signal) && all(c("buy", "sell") %in% names(signal)) &&
    ok1(signal$buy) && ok1(signal$sell) && length(signal$buy) == length(signal$sell)
  if (!ok) {
    if (is.null(i)) chk_stop("e5.signal", fn) else chk_stop("e5.when", fn, i)
  }
  invisible(signal)
}

#' Signale in einen dauerhaften Zustand uebersetzen
#'
#' \code{TRUE} ab einem Kaufsignal bis zum naechsten Verkaufssignal (wie die
#' Ein-/Ausstiegslogik von \code{simulation()}). Zeilen, in denen beide
#' Signale \code{FALSE} sind (z. B. innerhalb eines Hysterese-Bands) oder
#' beide \code{TRUE}, aendern den Zustand nicht. So lassen sich Signale als
#' "investiert ja/nein" auswerten oder als Bedingung in [tactical_rules()]
#' verwenden (dort geschieht die Umwandlung automatisch).
#'
#' @param signal \code{list(buy, sell)} mit logischen Vektoren gleicher
#'   Laenge (z. B. aus [signal_sma()]); NA vorher durch \code{FALSE}
#'   ersetzen (die Signal-Bausteine liefern keine NA).
#'   Seit 1.6.4 nur TRUE/FALSE oder 0/1 (NA erlaubt) und gleiche Laenge, sonst Fehler.
#' @param initial Logischer Zustand vor dem ersten Signal (Standard
#'   \code{FALSE} = nicht investiert).
#' @return Logischer Vektor gleicher Laenge (\code{TRUE} = investiert).
#' @seealso [signals], [tactical_rules()]
#' @examples
#' x <- c(100, 102, 105, 103, 99, 97, 100, 104)
#' signal_state(list(buy = x > 101, sell = x < 98))
#' set.seed(1)
#' p <- 100 * cumprod(1 + rnorm(1000, 2e-4, 0.01))
#' table(signal_state(signal_sma(p, 200, band = 2)))
#' @export
signal_state <- function(signal, initial = FALSE) {
  .e5_signal(signal, "signal_state")                     # seit 1.6.4
  chk_bool1(initial, "signal_state", "initial")
  # seit 1.7.0 im Kern (sl_sig_state, core/slc_ind_sig.cpp; zeilenweise, auch bei Zeitreihen); Attribute wie rep(initial, n)
  st <- rep(initial, length(signal$buy))
  st[] <- .Call(C_sl_sig_state, as.double(signal$buy), as.double(signal$sell), initial)
  st
}

#' Momentum-Score
#'
#' Mittlere Rendite ueber mehrere Rueckblicke (Monate, kalenderbasiert) je
#' Anlage, z. B. der "13612"-Score (1, 3, 6, 12 Monate). Mit
#' \code{type = "13612w"} gewichtet wie bei Keller & Keuning:
#' \eqn{(12 r_1 + 4 r_3 + 2 r_6 + r_{12}) / 4}.
#' Seit 1.6.6 mit eigenen Gewichten je Rueckblick
#' (\code{weights}: Score \eqn{w_1 r_1 + w_2 r_2 + \dots}, Summe von links;
#' \code{weights = c(3, 1, 0.5, 0.25)} zu \code{lookbacks = c(1, 3, 6, 12)}
#' ist bis auf Rundung gleich \code{"13612w"}) und Rueckblicken in Handelstagen
#' (\code{unit = "days"}: Kurs des Handelstags \eqn{d}
#' Handelstage vor dem letzten Handelstag der Zeile; Handelstage je Anlage wie
#' bei den Indikatoren, siehe [series_trading_days()]: Attribut \code{filled}
#' der Tabelle, ohne \code{filled} bei Kalendertagsdaten mit Sonntagszeilen
#' nur Tage mit veraendertem Kurs, Zeilen ohne Kurs zaehlen nicht; das Ergebnis
#' des letzten Handelstags gilt auch fuer die folgenden uebrigen Zeilen).
#'
#' Die Rendite \eqn{r_m} je Zeile ist der aktuelle Kurs geteilt durch den
#' Kurs der letzten Zeile mit Datum am oder vor dem Tag \eqn{m} Monate
#' zuvor, minus 1 (als Anteil, 0.05 = 5 %). Hat der Zielmonat weniger Tage,
#' gilt sein letzter Tag (31.03. minus 1 Monat = 28.02. bzw. 29.02.;
#' in 0.5.0 (Vorfassung vor den Korrekturen) lief der Rueckblick wie bei [seq.Date()] in den Folgemonat
#' ueber, z. B. auf den 02.03.). Luecken in den Kursen werden
#' per LOCF gefuellt; Handels- und Kalendertagsdaten funktionieren
#' gleichermassen. Grundlage fuer [tactical_rotation()].
#'
#' @param data data.frame mit Spalte \code{date} (Klasse Date) und
#'   Kursspalten (Niveaus).
#'   Seit 1.6.4 Datum aufsteigend ohne NA, Kursspalten numerisch (kein Faktor).
#' @param assets Zeichenvektor der Kursspalten.
#' @param lookbacks Rueckblicke in Kalendermonaten (Standard
#'   \code{c(1, 3, 6, 12)}); bei \code{type = "13612w"} ignoriert.
#'   Seit 1.6.4 ganze Zahlen von 1 bis 1200 (kein Blick in die Zukunft);
#'   seit 1.6.6 mit \code{unit = "days"} Handelstage, ganze Zahlen von 1 bis 36525.
#' @param type \code{"average"} (Standard; ungewichtetes Mittel der
#'   Renditen) oder \code{"13612w"} (gewichtet, Rueckblicke fest 1, 3, 6, 12).
#' @param weights Seit 1.6.6: Gewichte je Rueckblick (endliche Zahlen, eine je
#'   Rueckblick; Standard \code{NULL} = wie \code{type}); nicht mit \code{"13612w"}.
#' @param unit Seit 1.6.6: Einheit der Rueckblicke, \code{"months"} (Standard,
#'   Kalendermonate) oder \code{"days"} (Handelstage, ganze Zahlen 1 bis 36525);
#'   \code{"days"} nicht mit \code{"13612w"}.
#' @return Numerische Matrix Zeilen von \code{data} x \code{assets} mit dem
#'   Score als Anteil (NA, solange die Historie fuer den laengsten
#'   Rueckblick zu kurz ist).
#' @seealso [tactical_rotation()], [signal_momentum()]
#' @examples
#' set.seed(1); n <- 2 * 365
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n),
#'                 aktien = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)),
#'                 anleihen = 100 * cumprod(1 + rnorm(n, 1e-4, 0.003)))
#' ms <- momentum_score(d, c("aktien", "anleihen"))
#' tail(ms, 3)
#' tail(momentum_score(d, c("aktien", "anleihen"), type = "13612w"), 3)
#' @export
momentum_score <- function(data, assets, lookbacks = c(1, 3, 6, 12), type = c("average", "13612w"), weights = NULL,
                           unit = c("months", "days")) {
  fn <- "momentum_score"
  .e5_choice(type, c("average", "13612w"), fn, "type")   # Pruefung (Meldung auswahl)
  type <- match.arg(type)
  .e5_choice(unit, c("months", "days"), fn, "unit")      # seit 1.6.6
  unit <- match.arg(unit)
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(momentum_score(s$data, assets, lookbacks, type, weights, unit), s$o))
  d <- .e5_data_dates(data, fn, "momentum_score: data$date"); n <- length(d)   # seit 1.6.4
  .e5_names(assets, fn, "assets")
  if (unit == "months") {
    .e5_lookbacks(lookbacks, fn)                          # seit 1.6.4 ganze Zahlen 1 bis 1200
  } else {
    chk_nofactor(lookbacks, fn, "lookbacks"); chk_intvec(lookbacks, fn, "lookbacks", lo = 1)
    chk_max(lookbacks, 36525, fn, "lookbacks")
  }
  miss <- setdiff(assets, names(data)); if (length(miss)) stop(chk_msg("m.momentum_score", paste(miss, collapse = ", ")))
  .e5_numcols(data, assets, fn)
  if (type == "13612w" && (!is.null(weights) || unit == "days")) chk_stop("i2.typ_13612w", fn)
  if (!is.null(weights)) {
    chk_nofactor(weights, fn, "weights")
    if (!(is.numeric(weights) && is.null(dim(weights)) && length(weights) == length(lookbacks) &&
          all(is.finite(weights)))) chk_stop("i2.weights", fn, length(lookbacks))
    weights <- as.double(weights)
  }
  if (type == "13612w") lookbacks <- c(1, 3, 6, 12)
  styp <- if (!is.null(weights)) 2L else if (type == "13612w") 1L else 0L
  # seit 1.6.0 im Kern (sl_mom_score: Rueckblickzeilen ganzzahlig, LOCF, Renditen, Scores); seit 1.7.0 immer (bis
  # 1.6.6 ausserhalb der Jahre 1000 bis 9000 ein eigener Rueckfallzweig, der jenseits des Jahres 9999 NA bzw. einen
  # Fehler von as.Date lieferte)
  dn <- unclass(d)
  # seit 1.6.6: unit = "days" zaehlt Handelstage je Anlage wie die Indikatoren (Kern
  # trading_mask, Modus "auto": Attribut filled, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Zeilen ohne Kurs zaehlen nicht,
  # seit 1.7.0 Regel "wert" der Maske statt im Kern der Scores)
  hmask <- function(a) .Call(C_gka_mask, as.numeric(data[[a]]), .ind_filled(data, a, as.numeric(dn)), as.numeric(dn),
                             .IND_MASK[["auto"]], .HANDEL[["wert"]])$mask
  X <- vapply(assets, function(a) as.numeric(data[[a]]), numeric(n))
  M <- if (unit == "days") vapply(assets, function(a) as.integer(hmask(a)), integer(n)) else NULL
  S <- .Call(C_sl_mom_score, as.double(dn), as.integer(lookbacks), as.double(X), styp,
             if (unit == "days") 1L else 0L, weights, M)
  # Spaltennamen wie bis 1.6.6 (benannte assets: Namen ab zwei Zeilen, wie vapply im frueheren Rueckfallzweig)
  dimnames(S) <- list(NULL, if (n > 1L && !is.null(names(assets))) names(assets) else unname(assets))
  S
}

# Schwankung einer Anlage fuer tactical_rotation(weighting = "inverse_vol") (seit 1.6.6): Wurzel des
# Mittels der quadrierten Log-Renditen der letzten n Handelstage, je Zeile (Nicht-Handelstage mit dem Vorwert, vor dem
# ersten vollen Fenster NA); mindestens sqrt(1e-12). Handelstage wie die Indikatoren (Kern trading_mask, Modus "auto":
# Attribut filled der Tabelle, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag) mit endlichem Log-Kurs; Rendite = Log-Kurs minus Log-Kurs
# des vorigen solchen Tages; Fenster ueber die Renditen im Kern der Indikatoren (indicator_rolling, stat = "mean").
# Seit 1.7.0 "endlicher Log-Kurs" als Regel "positiv" der Maske (Kurs endlich und > 0) und die Rechnung im Kern (rot_vol,
# core/slk_ind_signal.h); die Warnung von log() bei negativem Kurs aus dem Zaehler des Kerns
.rot_vol <- function(data, a, day, n) {
  x <- as.numeric(data[[a]])
  mk <- .Call(C_gka_mask, x, .ind_filled(data, a, day), day, .IND_MASK[["auto"]], .HANDEL[["positiv"]])
  r <- .Call(C_ind_rotvol, x, mk$mask, as.integer(n))
  if (r$neg > 0) warning(simpleWarning("NaNs produced", quote(log(x))))
  r$vol
}

# Handelstage der Risikoanlagen (seit 1.7.0; Kern trading_mask: Attribut filled der Spalte, sonst Regel auto, Zeilen ohne
# Kurs zaehlen nicht): eine Zeile zaehlt, wenn mindestens eine Risikoanlage handelt
.tac_handel <- function(data, risky, day) {
  fm <- attr(data, "filled"); hd <- rep(FALSE, length(day))
  for (a in risky) {
    x <- as.numeric(data[[a]])
    f <- if (is.matrix(fm) && nrow(fm) == length(x) && a %in% colnames(fm)) as.logical(fm[, a]) %in% TRUE
    hd <- hd | as.logical(.Call(C_gka_mask, x, f, if (is.null(f)) day, .IND_MASK[[if (is.null(f)) "auto" else "filled"]],
                                .HANDEL[["wert"]])$mask)
  }
  hd
}

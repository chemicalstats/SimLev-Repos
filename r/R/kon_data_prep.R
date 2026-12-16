# =============================================================================
#  kon_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
#  series_align()        Quellen nach Datum zusammenfuehren, Kalender, Fuellung
#  series_check()        Pruefbericht: Luecken, Ausreisser, Spikes, Splits,
#                        stehende Kurse, Datumsprobleme
#  series_align_macro()         Makroreihen (Inflation, Zinsen, Spreads) mit
#                        Veroeffentlichungsverzug auf den Tageskalender legen
#  series_convert_currency()    Waehrungsumrechnung ueber eine Kursreihe
#  series_deflate()             reale Werte ueber einen Preisindex
#  series_splice()       Ketten aus mehreren Reihen (Proxy -> Index -> Fonds)
#  strategy_from_weights(), portfolio_template()  Portfolios aus Gewichten
#                        bzw. bekannten Vorlagen
#
# Diese Datei enthaelt: .DATE_RX, .to_date(), .e5_names(), .num_text_cols(), .num_text_stop(), .dp_frame(),
#   .sl_rollen(), .sl_rollen_setzen(), .sl_rollen_pruefen(), series_roles(), .CHK_DATUM, .CHK_SPALTE,
#   print.SimLevDataCheck(), .cpi_level(), .cpi_end_warn().
# .Call-Huellen: src/b_gka.cpp (C_ind_mask, C_sl_kal_kalender, C_sl_kal_spalte); src/b_kon.cpp (C_sl_kal_align_col,
#   C_sl_kal_macro, C_sl_kal_splice, C_sl_kal_umrechnen, C_sl_series_dates, C_sl_series_scan), registriert in
#   src/init.cpp; Rechnung in slc_gka_kal.cpp, slc_gka_kal.h, slc_kon_chk.cpp, slc_kon_chk.h, slc_kon_kal.cpp,
#   slc_kon_kal.h, slk_gka_handel.h (Kopien von core/).
# =============================================================================

#' Datumsangaben in Date umwandeln
#'
#' POSIXct/POSIXlt ergeben den Kalendertag in ihrer eigenen Zeitzone (nicht
#' UTC wie [as.Date()]), Text nur die Formate "JJJJ-MM-TT" und
#' "JJJJ/MM/TT" mit vierstelliger Jahreszahl am Anfang (jedes Jahr ab 0001;
#' so wird z. B. "31-12-2024" nicht als Jahr 31 gelesen), danach seit 1.6.5 nur
#' das Ende oder eine Uhrzeit ("2024-01-05 10:30", "2024-01-05T10:30:00Z");
#' numerische Werte (ausser nur NA, seit 1.6.5 NA)
#' und (seit 1.6.4) Faktoren werden abgelehnt. Mit \code{strict = TRUE} Fehler fuer nicht lesbare Werte,
#' sonst NA. Leere Eintraege ergeben NA. Seit 1.7.0 Fehler fuer Tage vor dem
#' 01.01.0001 (auch mit \code{strict = FALSE}; Meldung wie bei Einzeldaten).
#' @keywords internal
#' @noRd
.DATE_RX <- "^[0-9]{4}[-/][0-9]{1,2}[-/][0-9]{1,2}([ T][0-9]{1,2}:[0-9]{2}.*)?$"
.to_date <- function(x, what = "date", strict = TRUE) {
  # seit 1.7.0 ohne Tage vor dem 01.01.0001 (chk_tage_ab1; bis 1.6.6 angenommen)
  if (inherits(x, "Date")) return(chk_tage_ab1(x, what))
  if (inherits(x, "POSIXt")) return(chk_tage_ab1(as.Date(format(x, "%Y-%m-%d")), what))
  if (is.factor(x)) chk_stop("e5.datum_faktor", what)   # seit 1.6.4 (bis 1.6.3 still als Text)
  # seit 1.6.4 ohne Eingabewert in der Meldung (bis 1.6.3 "z. B. <Wert>")
  # seit 1.6.5: ein Zahlenvektor nur aus NA ergibt NA wie in Python und Julia (bis 1.6.4 Fehler)
  if (is.numeric(x) && !(length(x) && all(is.na(x))))
    stop(chk_msg("a.m_to_date", what))
  s <- trimws(as.character(x)); s[!is.na(s) & s == ""] <- NA
  d <- as.Date(s, format = "%Y-%m-%d"); i <- is.na(d) & !is.na(s)
  if (any(i)) d[i] <- as.Date(s[i], format = "%Y/%m/%d")
  # vierstellige Jahreszahl vorn (kein "TT-MM-JJJJ"); seit 1.6.5 nach dem Tag nur
  # das Ende oder eine Uhrzeit (Leerzeichen oder "T", dann Stunde:Minute ...; bis 1.6.4 wurde "2024-01-011" still als
  # 01.01.2024 gelesen)
  bad <- which((is.na(d) | !grepl(.DATE_RX, s)) & !is.na(s))
  if (length(bad) && strict)
    stop(chk_msg("e.datum_format", what, length(bad), bad[1]))   # seit 1.6.5 sprachneutral
  d[bad] <- NA
  chk_tage_ab1(d, what)
}

# Vektor nicht leerer Namen (Spalten bzw. Anlagen), mindestens einer; kein Faktor
.e5_names <- function(x, fn, arg, null_ok = FALSE) {
  if (is.null(x) && null_ok) return(invisible(x))
  chk_nofactor(x, fn, arg)
  if (!(is.character(x) && length(x) >= 1L && !anyNA(x) && all(nzchar(x)))) chk_stop("e3.namen", fn, arg)
  invisible(x)
}

#' Text- oder Faktorspalten, die wie Zahlen aussehen (z. B. Kurse mit Dezimalkomma)
#' @keywords internal
#' @noRd
.num_text_cols <- function(x, exclude = character(0)) {
  cand <- setdiff(names(x)[vapply(x, function(v) is.character(v) || is.factor(v), TRUE)], exclude)
  cand[vapply(cand, function(k) {
    s <- trimws(as.character(x[[k]])); s <- s[!is.na(s) & s != ""]
    # Anteil (mindestens 90 % der Werte) seit 1.7.0 im Kern (research_vec op 59 Art 10)
    .da_rv(10, grepl("^[-+]?[0-9][0-9.,' ]*([eE][-+]?[0-9]+)?$", s) & !grepl("^[0-9]{1,2}[.][0-9]{1,2}[.][0-9]{2,4}$", s),
           0.9, 1) == 1
  }, TRUE)]
}

#' Fehlermeldung fuer Zahlen als Text
#' @keywords internal
#' @noRd
.num_text_stop <- function(x, cols, name) {
  # seit 1.6.4 ohne Beispielwert aus den Daten
  chk_stop("e.zahl_text", name, paste0("'", cols, "'", collapse = ", "))   # seit 1.6.5 sprachneutral
}

#' Eine Quelle in data.frame(date, ...) mit numerischen Spalten wandeln
#' @keywords internal
#' @noRd
.dp_frame <- function(x, name, fn = NULL, extra = NULL) {
  if (is.numeric(x) && !is.null(names(x))) x <- data.frame(date = .to_date(names(x), sprintf("'%s' (Namen)", name)), value = unname(x))
  if (!is.data.frame(x)) stop(chk_msg("a.m_dp_frame", name))
  # seit 1.7.0 extra: Datumsspalte, die mit den Zeilen mitgeht (series_align_macro(release =)); Ergebnis Spalte .extra
  ex <- NULL
  if (!is.null(extra)) {
    ex <- as.numeric(.to_date(x[[extra]], sprintf("'%s': Spalte '%s'", name, extra)))
    x <- x[names(x) != extra]
  }
  dcol <- if ("date" %in% names(x)) "date" else {
    dc <- names(x)[vapply(x, function(v) inherits(v, c("Date", "POSIXt")), TRUE)]   # Datumsspalte bevorzugt
    if (length(dc)) dc[1] else names(x)[1]
  }
  if (!is.null(fn) && is.factor(x[[dcol]])) chk_stop("spalte_faktor", fn, dcol)   # seit 1.6.4
  if (is.numeric(x[[dcol]]))
    stop(chk_msg("a.m_dp_frame_2", name, dcol))
  num <- setdiff(names(x)[vapply(x, is.numeric, TRUE)], dcol)
  rn <- num[num == "X" & vapply(num, function(k) isTRUE(all(x[[k]] == seq_len(nrow(x)))), TRUE)]
  if (length(rn) && length(num) > 1L) {
    message(sprintf("Hinweis: '%s': Spalte 'X' (Zeilennummern, z. B. aus write.csv) wird ignoriert.", name))
    num <- setdiff(num, rn)
  }
  txt <- .num_text_cols(x, dcol)
  if (length(txt)) .num_text_stop(x, txt, name)
  if (!length(num)) stop(chk_msg("a.m_dp_frame_3", name))
  out <- data.frame(date = .to_date(x[[dcol]], sprintf("'%s': Spalte '%s'", name, dcol)), x[num], check.names = FALSE)
  if (length(num) == 1L) names(out)[2] <- name
  if (!is.null(ex)) out$.extra <- ex
  out <- out[!is.na(out$date), , drop = FALSE]
  # seit 1.6.5: eine Quelle ohne Zeilen mit Meldung (bis 1.6.4 Rohfehler "missing value where TRUE/FALSE
  # needed")
  if (!nrow(out) && !is.null(fn)) chk_stop("zeilen_keine", fn, sprintf("'%s'", name))
  out <- out[order(out$date), , drop = FALSE]
  dup <- duplicated(out$date, fromLast = TRUE)
  if (any(dup)) { message(sprintf("Hinweis: '%s' hat %d doppelte Daten; der letzte Wert je Datum wird verwendet.", name, sum(dup)))
                  out <- out[!dup, , drop = FALSE] }
  out
}

#' Datenquellen nach Datum zusammenfuehren
#'
#' Einstieg fuer eigene Daten: Fuehrt Kursreihen aus verschiedenen Quellen
#' (z. B. mit [utils::read.csv()] eingelesene Dateien) auf einen gemeinsamen
#' Kalender zusammen und liefert einen data.frame mit Spalte `date` (Klasse
#' Date) und je einer numerischen Spalte pro Reihe. Erwartet werden
#' Niveaus (Kurse, Indexstaende), keine Renditen: Luecken werden mit dem
#' letzten Kurs (LOCF) oder linear gefuellt, was nur fuer Niveaus sinnvoll
#' ist. Renditereihen vorher in einen Index umrechnen, z. B.
#' `100 * cumprod(1 + r)`.
#'
#' Mit `calendar = "day"` (Standard) entsteht ein lueckenloser
#' Kalendertags-Kalender: Wochenenden und Feiertage werden gefuellt, und
#' unterschiedliche Boersenkalender (z. B. US- und EU-Feiertage) werden ohne
#' Zeilenverlust vereinheitlicht. Das Ergebnis passt direkt in
#' [simulation()], [series_check()], [result_analysis()] (je Reihe als
#' `data.frame(date, value)`) und die Gewichts-Erzeuger wie
#' [tactical_rules()]. [simulation()], [tactical_simulation()] und
#' [result_analysis()] werten das Attribut `filled` aus: Ein Tag, an dem keine
#' Anlage der Strategie einen echten Kurs hat, gilt als aufgefuellt (kein
#' Handel, nicht in den Risikokennzahlen) - genau wie Kalendertage, die
#' [simulation()] bei Handelstagsdaten selbst per LOCF auffuellt.
#'
#' Je Quelle gilt: Fehlt eine Spalte `date`, wird die erste Spalte der Klasse
#' Date bzw. POSIXct als Datum verwendet, sonst die erste Spalte (eine
#' numerische erste Spalte, etwa Zeilennummern `X` aus [utils::write.csv()],
#' wird als Datum abgelehnt; eine Spalte `X` mit den Zeilennummern 1, 2, ...
#' wird neben weiteren Wertspalten mit Hinweis ignoriert). Zeichenketten
#' muessen das Format `"JJJJ-MM-TT"` haben; andere Formate wie
#' `"31.12.2024"` vorher mit dem Argument `format` von [as.Date()]
#' umwandeln, siehe Beispiel (nicht lesbare Daten und Texte ohne
#' vierstellige Jahreszahl am Anfang sind ein Fehler). POSIXct-Zeitstempel zaehlen mit dem Kalendertag in ihrer
#' eigenen Zeitzone. Uebernommen werden nur numerische Spalten; andere
#' Text-Spalten fallen weg, Text- oder Faktorspalten, die wie Zahlen
#' aussehen (etwa Kurse mit Dezimalkomma, als Text eingelesen), sind ein
#' Fehler. Zeilen ohne Datum werden entfernt, die Zeilen nach Datum
#' sortiert, bei doppeltem Datum gilt der letzte Wert (mit Hinweis).
#'
#' Kurse mit vielen Stellen: Gleiche Ergebnisse in R, Python und Julia setzen
#' Bit fuer Bit gleich gelesene Daten voraus. R (`read.csv()`, `as.numeric()`)
#' rundet Dezimaltext mit 15 signifikanten Stellen, wie ihn `write.csv()`
#' schreibt, nicht immer korrekt: In einer Probe mit 100 000 Kursen lagen bei 15
#' Stellen 33 Werte eine Einheit der letzten Stelle neben dem korrekt gerundeten
#' Wert, bei 17 Stellen keiner. `pandas.read_csv()` mit Voreinstellung traf bei
#' 15 Stellen alle, bei 17 Stellen 30 445 nicht (korrekt mit `float_precision =
#' "round_trip"`); Python `float()` und Julia `parse()` runden korrekt. Die
#' Abweichung ist winzig, kann aber eine Schaetzung mit flachem Optimum
#' verschieben (in einer Probe eine MS-GARCH-Schaetzung um relativ 1e-8). Fuer
#' gleiche Ergebnisse Kurse mit 17 Stellen schreiben und in pandas mit
#' `float_precision = "round_trip"` lesen.
#'
#' @param ... Benannte Quellen (Name = Spaltenname im Ergebnis):
#'   \code{data.frame(date, value)} mit genau einer numerischen Spalte (sie
#'   wird nach dem Argument benannt), \code{data.frame(date, A, B, ...)} mit
#'   mehreren numerischen Spalten (Spaltennamen bleiben erhalten und muessen
#'   ueber alle Quellen eindeutig sein) oder benannte numerische Vektoren mit
#'   Datumsnamen (\code{c("2024-01-02" = 100, ...)}).
#' @param calendar Zeilen des Ergebnisses: \code{"day"} (Standard; alle
#'   Kalendertage), \code{"union"} (alle Daten, an denen mindestens eine
#'   Quelle notiert) oder \code{"intersect"} (nur Daten, an denen alle
#'   Quellen notieren).
#' @param range Zeitraum: \code{"common"} (Standard; vom spaetesten Start bis
#'   zum fruehesten Ende aller Quellen) oder \code{"all"} (gesamter Zeitraum;
#'   ausserhalb der Laufzeit einer Reihe NA).
#' @param fill Fuellung fehlender Werte: \code{"locf"} (Standard; letzter
#'   Wert), \code{"linear"} (lineare Interpolation) oder \code{"none"}.
#'   Gefuellt wird nur innerhalb der Laufzeit einer Reihe (erstes bis letztes
#'   vorhandenes Datum).
#' @param max_gap Hoechste Luecke in Kalendertagen zwischen zwei vorhandenen
#'   Werten, die noch gefuellt wird; laengere Luecken bleiben NA (mit
#'   Hinweis). Standard \code{Inf} = alle Luecken fuellen.
#'   Seit 1.6.4 Zahl >= 0 oder Inf.
#' @param start,end Optional Beginn und Ende des Zeitraums (Date oder
#'   \code{"JJJJ-MM-TT"}); \code{NULL} = durch \code{range} bestimmt.
#' @param roles Seit 1.7.0: Rolle je Spalte des Ergebnisses wie bei
#'   [series_roles()] (benannter Vektor, z. B. \code{c(zins = "stufe")});
#'   \code{NULL} (Standard) = keine Angabe.
#' @return data.frame mit Spalte \code{date} (Klasse Date) und je einer
#'   numerischen Spalte pro Reihe, mit Attribut \code{filled} (logische
#'   Matrix Zeilen x Reihen, TRUE = gefuellter Wert) und mit \code{roles}
#'   dem Attribut \code{roles} (siehe [series_roles()]).
#' @seealso [series_check()] zur Pruefung, [series_splice()],
#'   [series_convert_currency()], [series_roles()], [simulation()]
#' @examples
#' a <- data.frame(date = as.Date("2024-01-01") + c(0, 1, 2, 5), value = c(100, 101, 102, 103))
#' b <- data.frame(date = as.Date("2024-01-02") + 0:5, value = 50 + 0:5)
#' series_align(us = a, eu = b)
#'
#' # Eigene Daten: CSV mit Handelstagen (ohne Wochenenden), Datum als TT.MM.JJJJ
#' set.seed(1)
#' tage <- seq.Date(as.Date("2022-01-03"), by = "day", length.out = 730)
#' tage <- tage[!format(tage, "%u") %in% c("6", "7")]
#' csv <- file.path(tempdir(), "etf.csv")
#' write.csv(data.frame(Datum = format(tage, "%d.%m.%Y"),
#'                      Kurs = 100 * cumprod(1 + rnorm(length(tage), 3e-4, 0.01))),
#'           csv, row.names = FALSE)
#' roh <- read.csv(csv)
#' roh$Datum <- as.Date(roh$Datum, format = "%d.%m.%Y")
#' d <- series_align(etf = roh)    # erste Spalte = Datum, Wertspalte heisst "etf"
#' head(d, 4)
#' colSums(attr(d, "filled"))      # gefuellte Wochenendtage
#' res <- simulation(d, create_strategy(etf = asset_config("etf", "bnh")))
#' @export
series_align <- function(..., calendar = c("day", "union", "intersect"), range = c("common", "all"),
                         fill = c("locf", "linear", "none"), max_gap = Inf, start = NULL, end = NULL, roles = NULL) {
  fn <- "series_align"
  .e5_choice(calendar, c("day", "union", "intersect"), fn, "calendar")   # Pruefung (Meldung auswahl)
  calendar <- match.arg(calendar)
  .e5_choice(range, c("common", "all"), fn, "range")   # Pruefung (Meldung auswahl)
  range <- match.arg(range)
  .e5_choice(fill, c("locf", "linear", "none"), fn, "fill")   # Pruefung (Meldung auswahl)
  fill <- match.arg(fill)
  # seit 1.6.4: max_gap Zahl >= 0 oder Inf, start/end Datum (keine Zahl)
  if (!(is.numeric(max_gap) && !is.factor(max_gap) && length(max_gap) == 1L && !is.na(max_gap) && max_gap >= 0))
    chk_stop("e5.max_gap", fn)
  start <- chk_date1(start, fn, "start", null_ok = TRUE); end <- chk_date1(end, fn, "end", null_ok = TRUE)
  src <- list(...)
  if (!length(src) || is.null(names(src)) || any(names(src) == "")) stop(chk_msg("m.series_align"))
  fr <- Map(function(x, nm) .dp_frame(x, nm, fn), src, names(src))
  first <- do.call(c, lapply(fr, function(f) f$date[1])); last <- do.call(c, lapply(fr, function(f) f$date[nrow(f)]))
  s0 <- if (!is.null(start)) .to_date(start, "series_align: start"); e0 <- if (!is.null(end)) .to_date(end, "series_align: end")
  # Zeitraum seit 1.7.0 im Kern (research_vec op 59 Art 5; max()/min() wie R)
  z <- .da_rv(5, c(as.numeric(first), as.numeric(last), as.numeric(s0), as.numeric(e0)),
              c(length(first), length(s0), length(e0), range == "common", !is.null(start), !is.null(end)), 2)
  lo <- z[1]; hi <- z[2]
  if (lo > hi) stop(chk_msg("a.m_series_align"))
  # seit 1.7.0 Rollen je Spalte (Pruefung gegen die Spalten aller Quellen vor dem Rechnen)
  if (!is.null(roles)) roles <- .sl_rollen_pruefen(roles, unlist(lapply(fr, function(f) setdiff(names(f), "date"))), fn)
  # seit 1.7.0 Kalender und Spaltenschritt im Kern (sl_kal_kalender, sl_kal_align_col; core/slc_gka_kal.cpp, core/slc_kon_kal.cpp)
  fd <- lapply(fr, function(f) unclass(f$date))
  dates <- .Call(C_sl_kal_kalender, match(calendar, c("day", "union", "intersect")) - 1L, as.numeric(lengths(fd)),
                 as.numeric(unlist(fd, use.names = FALSE)), as.numeric(lo), as.numeric(hi))
  # Speichertyp wie c()/unique() bzw. a[a %in% b] bis 1.6.6
  if ((calendar == "union" && all(vapply(fd, is.integer, TRUE))) || (calendar == "intersect" && is.integer(fd[[1]])))
    dates <- as.integer(dates)
  dates <- .Date(dates)
  out <- data.frame(date = dates)
  filled <- list()
  dn <- as.numeric(dates); fu <- c(locf = 2L, linear = 4L, none = 0L)[[fill]]
  for (f in fr) {
  fdn <- as.numeric(f$date)
  for (k in setdiff(names(f), "date")) {
    if (k %in% names(out)) stop(chk_msg("a.m_series_align_2", k))
    # Rolle (seit 1.7.0 aus roles, ohne Angabe kurs; wirkt im Kern noch nicht); gefuellt nur in der Laufzeit der
    # Quelle, lange Luecken (max_gap) bleiben NA
    rl <- if (!is.null(roles) && k %in% names(roles) && !is.na(roles[[k]])) .ROLLEN[[roles[[k]]]] else 0L
    a <- .Call(C_sl_kal_align_col, dn, fdn, f[[k]], rl, fu, fdn[1], fdn[length(fdn)], as.double(max_gap))
    if (a[[3]] > 0) message(sprintf("Hinweis: '%s': %d L\u00fccken > %g Tage bleiben NA.", k, as.integer(a[[3]]), max_gap))
    out[[k]] <- a[[1]]
    filled[[k]] <- a[[2]]
  }
  }
  attr(out, "filled") <- do.call(cbind, filled)
  if (!is.null(roles)) out <- .sl_rollen_setzen(out, roles[!is.na(roles)])
  out
}

# Rollen der Tabelle (Attribut roles; seit 1.7.0): benannter Zeichenvektor der Spalten von data (ohne date) mit Rolle,
# in der Reihenfolge der Spalten; Eintraege fuer fehlende Spalten oder mit unbekannter Rolle zaehlen nicht
.sl_rollen <- function(data) {
  r <- attr(data, "roles")
  leer <- stats::setNames(character(0), character(0))
  if (!is.character(r) || !is.null(dim(r)) || is.null(names(r))) return(leer)
  sp <- setdiff(names(data), "date")
  ok <- names(r) %in% sp & !is.na(r) & r %in% names(.ROLLEN) & !duplicated(names(r))
  r <- r[ok]
  if (!length(r)) return(leer)
  r[order(match(names(r), sp))]
}
# Rollen an die Tabelle setzen (seit 1.7.0): Attribut roles (nur Spalten von data, in deren Reihenfolge) und Klasse
# SimLevRoles vor den Klassen von data, damit Spaltenauswahl und subset() die Rollen behalten (wie pandas); ohne Rolle
# beides entfernt
.sl_rollen_setzen <- function(data, r) {
  sp <- setdiff(names(data), "date")
  r <- r[names(r) %in% sp & !is.na(r)]
  cls <- setdiff(class(data), "SimLevRoles")
  if (!length(r)) {
    attr(data, "roles") <- NULL
    class(data) <- cls
    return(data)
  }
  attr(data, "roles") <- r[order(match(names(r), sp))]
  class(data) <- c("SimLevRoles", cls)
  data
}
#' Rollen bei Zeilen- und Spaltenauswahl behalten
#'
#' Seit 1.7.0: Auswahl aus einer Tabelle mit Rollen ([series_roles()]); das Ergebnis traegt die Rollen der
#' verbleibenden Spalten (auch nach \code{subset()}).
#' Gleich in Python (pandas attrs) und Julia (rows()); merge() verliert die Rollen in allen drei Sprachen.
#' @export
#' @noRd
`[.SimLevRoles` <- function(x, ...) {
  r <- .sl_rollen(x)
  y <- NextMethod()
  if (!is.data.frame(y)) return(y)
  .sl_rollen_setzen(y, r)
}
# Pruefung von roles (series_roles, series_align): benannter Zeichenvektor (oder nur NA), Namen eindeutig und Spalten
# aus spalten, Werte aus kurs/stufe/ereignis oder NA (entfernt die Rolle). Rueckgabe benannter Zeichenvektor
.sl_rollen_pruefen <- function(roles, spalten, fn) {
  chk_nofactor(roles, fn, "roles")
  nm <- names(roles)
  if (!((is.character(roles) || (is.logical(roles) && all(is.na(roles)))) && is.null(dim(roles)) && length(roles) &&
        !is.null(nm) && !anyNA(nm) && all(nzchar(nm))))
    chk_stop("kal.roles", fn)
  roles <- stats::setNames(as.character(roles), nm)
  if (anyDuplicated(nm)) chk_stop("e2.doppelt", fn, "roles")
  if (!all(is.na(roles) | roles %in% names(.ROLLEN))) chk_stop("kal.roles", fn)
  miss <- setdiff(nm, spalten)
  if (length(miss)) chk_stop("kal.roles_spalte", fn, paste0("'", miss, "'", collapse = ", "))
  roles
}

#' Rolle je Spalte einer Tabelle
#'
#' Seit 1.7.0. Liest oder setzt die Rolle der Spalten einer Tabelle (Attribut
#' \code{roles}): \code{"kurs"} (handelbarer Kurs; es zaehlen die Tage mit
#' Kurs), \code{"stufe"} (Wert, der an jedem Kalendertag gilt, bis ein neuer
#' kommt, z. B. Leitzins, Preisindex, Wechselkurs) oder \code{"ereignis"}
#' (Ereignis an einem Tag, z. B. Kauf- oder Verkaufssignal). Eine Spalte ohne
#' Angabe wird wie bisher behandelt.
#'
#' Die Rolle wird an der Tabelle getragen. Seit 1.7.0 wirkt die Rolle
#' \code{"stufe"}: Indikatoren, Signale und [series_trading_days()] zaehlen
#' bei einer solchen Spalte Kalendertage (Fenster und \code{lag}; der Wert
#' gilt bis zum naechsten, auch zwischen den Zeilen einer
#' Handelstagstabelle und in Zeilen ohne Wert), ohne die Hinweise zu
#' Handelstagen. Seit 1.7.0 wirkt die Rolle \code{"ereignis"} bei einer Kauf- oder Verkaufsspalte
#' von [simulation()] (\code{signal_buy}, \code{signal_sell}): ein Signal an einem Tag ohne Handel
#' gilt am naechsten Handelstag (Einzeltag-Signal; ohne Rolle bleibt eine Signalspalte ein Pegel,
#' und der Wert eines Tags ohne Handel wirkt nicht). Die Rolle \code{"kurs"} aendert noch kein
#' Ergebnis; fuer eine Spalte mit Rolle entfaellt der Hinweis auf
#' eine ruhige Reihe. Ohne Angabe nennt dieser Hinweis
#' \code{series_roles()}, wenn eine Spalte wie eine Stufenreihe aussieht
#' (mehr als 5 % der Werktage ohne Wertaenderung). In R traegt eine
#' Tabelle mit Rollen die Klasse \code{SimLevRoles}: \code{roles} bleibt
#' (wie in pandas) bei einer Zeilen- und Spaltenauswahl (\code{d[i, ]},
#' \code{d[, j]}, \code{d[j]}, \code{head()}, \code{subset()}),
#' \code{rbind()} und neuen Spalten (\code{d$x <- ...}) erhalten, geht aber
#' bei \code{merge()} (in allen Sprachen) und \code{transform()} verloren;
#' dann die Rollen erneut setzen (\code{series_roles()} zeigt, welche Rollen
#' eine Tabelle traegt).
#'
#' @param data data.frame mit Spalte \code{date} und Wertspalten.
#' @param roles \code{NULL} (Standard): Rollen lesen. Sonst ein nach Spalten
#'   benannter Zeichenvektor, z. B. \code{c(zins = "stufe", spx = "kurs")};
#'   \code{NA} entfernt die Rolle einer Spalte, nicht genannte Spalten
#'   behalten ihre Rolle.
#' @return Ohne \code{roles} ein benannter Zeichenvektor der Spalten mit
#'   Rolle (in der Reihenfolge der Spalten, leer ohne Rolle); mit \code{roles}
#'   \code{data} mit dem neuen Attribut \code{roles}.
#' @seealso [series_align()] (Argument \code{roles}),
#'   [series_trading_days()], [indicator_ma()]
#' @examples
#' d <- data.frame(date = as.Date("2024-01-01") + 0:9,
#'                 spx = 100 + 0:9, zins = rep(c(3.5, 3.75), each = 5))
#' d <- series_roles(d, c(zins = "stufe"))
#' series_roles(d)
#' series_roles(series_roles(d, c(zins = NA)))
#' @export
series_roles <- function(data, roles = NULL) {
  fn <- "series_roles"
  chk_df(data, fn, "data")
  alt <- .sl_rollen(data)
  if (is.null(roles)) return(alt)
  sp <- setdiff(names(data), "date")
  roles <- .sl_rollen_pruefen(roles, sp, fn)
  alt[names(roles)] <- roles
  .sl_rollen_setzen(data, alt[!is.na(alt)])
}

#' Kursreihen pruefen
#'
#' Erstellt einen Pruefbericht fuer eigene Kursreihen, bevor sie in
#' [simulation()] oder die Analysefunktionen gehen. Erwartet wird ein
#' data.frame mit Spalte `date` und Kursspalten (Niveaus, keine Renditen),
#' z. B. aus [series_align()]. Gemeldet werden: fehlende oder nicht lesbare
#' Daten (z. B. Leerzeile am Dateiende), doppelte oder unsortierte
#' Daten, Kalenderluecken (seit 1.6.5 ueber max(5, 1,5 x Median der Datumsabstaende) Tage, also bei
#' Tagesdaten ueber 5, bei Wochendaten ueber 10,5, bei Monatsdaten ueber rund 46 Tage), fehlende Werte innerhalb der
#' Laufzeit, Spruenge, wahrscheinliche Splits (Sprung nahe einem
#' ganzzahligen Verhaeltnis 2:1 bis 10:1 bzw. 1:2 bis 1:10, ohne Ruecklauf),
#' Spikes (Sprung mit sofortigem Ruecklauf, typischer Datenfehler), Werte
#' <= 0, seit 1.7.0 nicht endliche Werte (\code{Inf}, \code{-Inf}; Fundart "Wert nicht endlich")
#' und stehende Kurse. Die Funktion aendert die Daten nicht.
#'
#' Spruenge werden zwischen aufeinanderfolgenden vorhandenen endlichen Werten (NA
#' und seit 1.7.0 \code{Inf} uebersprungen) gemessen, also je Zeile, nicht je Kalendertag, und nur
#' zwischen zwei positiven Werten; Werte <= 0 (z. B. eine Zinsreihe mit
#' negativen Saetzen) erscheinen nur als "Wert <= 0".
#'
#' @param data data.frame mit Spalte \code{date} (Date oder
#'   \code{"JJJJ-MM-TT"}) und Kursspalten.
#' @param columns Zeichenvektor der zu pruefenden Spalten (Standard
#'   \code{NULL} = alle numerischen Spalten ausser \code{date}).
#'   Seit 1.6.4 muessen die Spalten vorhanden und numerisch sein und duerfen nicht doppelt vorkommen.
#' @param jump Sprungschwelle in Prozent (20 = 20 %): Veraenderung zum
#'   vorigen vorhandenen Wert, ab der ein Sprung gemeldet wird.
#' @param stale Mindestlaenge in Zeilen einer Folge unveraenderter Werte, die
#'   als stehender Kurs gemeldet wird (bei Kalendertagsdaten sind 2-4 Zeilen
#'   ueber Wochenenden und Feiertage normal).
#'   Seit 1.6.6: aufgefuellte Tage (Attribut \code{filled} aus \code{series_align}) zaehlen nicht mit; ohne \code{filled} alle Zeilen.
#' @param revert Ruecklauf am Folgetag als Anteil des Sprungs (0.8 = 80 %,
#'   gemessen in Log-Renditen), ab dem ein Sprung als Spike gilt.
#' @return Objekt der Klasse \code{SimLevDataCheck}, eine Liste mit
#'   \describe{
#'     \item{summary}{data.frame je Spalte: \code{column}, \code{start},
#'       \code{end} (erstes/letztes Datum mit Wert; seit 1.7.0 immer Klasse Date, ohne Werte NA),
#'       \code{n} (Werte),
#'       \code{missing} (NA innerhalb der Laufzeit), \code{jumps} (alle
#'       Spruenge ueber \code{jump}, einschliesslich Spikes und Splits),
#'       \code{spikes}, \code{splits}, \code{stale_max} (laengste Folge
#'       gleicher Werte in Zeilen), \code{nonpositive} (Anzahl Werte <= 0).}
#'     \item{issues}{data.frame je Fund: \code{column}, \code{date},
#'       \code{type} (Art des Funds), \code{value} (Kurs; bei Datumsfunden NA) und \code{info}
#'       (bei Spruengen die Veraenderung in Prozent, bei Kalenderluecken die
#'       Tage, bei stehenden Kursen die Zeilen). Seit 1.7.0 stehen die Tage einer
#'       Kalenderluecke wie beschrieben in \code{info} (bis 1.6.6 in \code{value}).}
#'     \item{settings}{benannter Vektor \code{jump}, \code{stale},
#'       \code{revert} und (seit 1.6.5) \code{gap} (verwendete Schwelle der Kalenderluecke in Tagen).}
#'   }
#'   \code{print()} zeigt die Zusammenfassung und die ersten
#'   \code{max_issues} (Standard 25) Funde.
#' @seealso [series_align()], [series_splice()]
#' @examples
#' set.seed(1); n <- 400
#' d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n),
#'                 A = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)))
#' d$A[100] <- d$A[100] * 1.5            # Ausreisser mit Ruecklauf (Spike)
#' d$A[300:n] <- d$A[300:n] / 2          # Split 2:1
#' d$A[200:215] <- d$A[200]              # stehender Kurs
#' chk <- series_check(d)
#' chk
#' chk$summary
#' @export
series_check <- function(data, columns = NULL, jump = 20, stale = 10, revert = 0.8) {
  fn <- "series_check"
  # seit 1.6.4: Tabelle mit Spalte date (kein Faktor), Spalten vorhanden, numerisch, ohne Doppel,
  # Schwellen als Zahlen
  chk_df(data, fn, "data")
  chk_cols(data, "date", fn)
  chk_col_nofactor(data, "date", fn)
  if (length(columns)) {                  # NULL oder leer: alle bzw. keine Spalten (wie bisher)
    .e5_names(columns, fn, "columns")
    if (anyDuplicated(columns)) chk_stop("e1.doppelt", fn, "columns")
    chk_cols(data, columns, fn)
    .e5_numcols(data, columns, fn)
  }
  chk_num1(jump, fn, "jump", lo = 0)
  chk_int1(stale, fn, "stale", lo = 1)
  chk_max(stale, SL_MAX_N, fn, "stale")
  chk_num1(revert, fn, "revert", lo = 0)
  d <- .to_date(data$date, "series_check: date", strict = FALSE)
  columns <- columns %||% setdiff(names(data)[vapply(data, is.numeric, TRUE)], "date")
  # seit 1.7.0: Funde und Zusammenfassung im gemeinsamen Kern (core/slc_kon_chk.cpp: sl_series_dates, sl_series_scan;
  # bis 1.6.6 je Sprache hier), die Texte je Fundart in .CHK_DATUM/.CHK_SPALTE; value immer als Zahl
  # seit 1.7.0 Regel 1 (Kalenderluecke: Tage in info, value NA; bis 1.6.6 in value) und Regel 8 (0 Zeilen: Fund "keine
  # Daten" mit Datum NA)
  dz <- .Call(C_sl_series_dates, as.numeric(d), 9L)
  gap <- dz$gap
  ic <- rep("date", length(dz$row)); ii <- dz$row; it <- .CHK_DATUM[dz$type]; iv <- dz$value; ifo <- dz$info
  na1 <- dz$type == 1L; it[na1] <- sprintf(it[na1], dz$row[na1])
  summ <- lapply(columns, function(k) {
    v <- as.numeric(data[[k]])
    # seit 1.6.6: aufgefuellte Tage (Attribut filled aus series_align) zaehlen bei stehenden Kursen nicht mit; seit
    # 1.7.0 als Maske der Handelstage aus dem Kern (Zeilen mit Wert, ohne aufgefuellte Tage)
    fk <- .ind_filled(data, k)
    hm <- .Call(C_ind_mask, v, fk, NULL, .IND_MASK[[if (is.null(fk)) "all" else "filled"]], .HANDEL[["wert"]])$mask
    # seit 1.7.0 Regel 2: +-Inf als eigene Fundart, Spruenge zwischen endlichen Werten (bis 1.6.6 Inf ohne Fund bzw.
    # "Sprung -100 %" am Folgetag, -Inf als "Wert <= 0")
    o <- .Call(C_sl_series_scan, v, hm, as.double(jump), as.double(revert), as.double(stale), 2L)
    if (o$code == 1L)   # Ruecklauf nicht entscheidbar (0 * Inf): Fehler wie bis 1.6.6 aus dem if
      stop(simpleError("missing value where TRUE/FALSE needed", quote(
        if (!is.na(nxt) && sign(nxt) != sign(r[j]) && abs(log1p(nxt)) >= revert * abs(log1p(r[j]))) {
          n_spike <- n_spike + 1L; skip <- c(skip, j + 1L); add(k, ri[j], "Spike (R\u00fccklauf am Folgetag)", v[ri[j]], 100 * r[j])
        } else if (abs(log(ratio / near)) < 0.02) {
          n_split <- n_split + 1L; add(k, ri[j], sprintf("m\u00f6glicher Split (Verh\u00e4ltnis %s)", if (near >= 1) sprintf("%g:1", near) else sprintf("1:%g", 1 / near)),
                                      v[ri[j]], 100 * r[j])
        } else add(k, ri[j], "Sprung", v[ri[j]], 100 * r[j]))))
    # seit 1.7.0 start/end als Datum auch ohne Werte (bis 1.6.6 logisches NA: stand die Spalte zuerst, wurden start
    # und end aller Spalten Tageszahlen)
    if (o$first == 0L) return(data.frame(column = k, start = as.Date(NA), end = as.Date(NA), n = 0L, missing = length(v),
                                         jumps = 0L,
                                         spikes = 0L, splits = 0L, stale_max = 0L, nonpositive = 0L))
    if (length(o$row)) {
      tx <- .CHK_SPALTE[o$type]; sp <- o$type == 3L
      if (any(sp)) tx[sp] <- sprintf(tx[sp], vapply(o$info2[sp], function(near)
        if (near >= 1) sprintf("%g:1", near) else sprintf("1:%g", 1 / near), ""))
      ic <<- c(ic, rep(k, length(o$row))); ii <<- c(ii, o$row); it <<- c(it, tx); iv <<- c(iv, o$value)
      ifo <<- c(ifo, o$info)
    }
    s <- as.integer(o$summ)
    data.frame(column = k, start = d[o$first], end = d[o$last], n = s[1], missing = s[2], jumps = s[3], spikes = s[4],
               splits = s[5], stale_max = s[6], nonpositive = s[7])
  })
  S <- do.call(rbind, summ)
  ii[ii == 0L] <- NA_integer_                                   # Fund ohne Zeile (keine Daten): Datum NA
  I <- data.frame(column = ic, date = d[ii], type = it, value = iv, info = ifo, stringsAsFactors = FALSE)
  structure(list(summary = S, issues = I, settings = c(jump = jump, stale = stale, revert = revert, gap = gap)),
            class = "SimLevDataCheck")
}

# Texte der Fundarten von series_check (Codes aus core/slc_kon_chk.h: Datum 1-4, je Spalte 1-5; seit 1.7.0)
.CHK_DATUM <- c("Datum fehlt oder nicht lesbar (Zeile %d)", "doppeltes Datum", "Datum nicht sortiert", "Kalenderl\u00fccke (Tage)",
                "keine Daten (0 Zeilen)")
.CHK_SPALTE <- c("Wert <= 0", "Spike (R\u00fccklauf am Folgetag)", "m\u00f6glicher Split (Verh\u00e4ltnis %s)", "Sprung",
                 "stehender Kurs (Zeilen)", "Wert nicht endlich")

#' @export
print.SimLevDataCheck <- function(x, max_issues = 25L, ...) {
  chk_int1(max_issues, "print", "max_issues", lo = 0)   # seit 1.6.5, vor der ersten Ausgabe
  cat("SimLev-Datenpr\u00fcfung\n\n")
  print(x$summary, row.names = FALSE)
  n <- nrow(x$issues)
  if (!n) { cat("\nKeine Auff\u00e4lligkeiten.\n"); return(invisible(x)) }
  cat(sprintf("\n%d Auff\u00e4lligkeiten%s:\n", n, if (n > max_issues) sprintf(" (erste %d)", max_issues) else ""))
  y <- utils::head(x$issues, max_issues)
  y$info <- ifelse(is.na(y$info), "", formatC(y$info, digits = 2, format = "f"))
  print(y, row.names = FALSE)
  invisible(x)
}

#' Makroreihen mit Veroeffentlichungsverzug auf den Tageskalender legen
#'
#' Ordnet niederfrequente Reihen (Inflation, Leitzins, Zinsstruktur,
#' Arbeitslosigkeit, ...) einem Tageskalender zu, und zwar so, wie sie zum
#' jeweiligen Tag bekannt waren: Ein Wert fuer den Referenzmonat Januar, der
#' Mitte Februar veroeffentlicht wird, gilt erst ab Mitte Februar. Ohne diesen
#' Verzug enthalten bedingte Analysen und Signale Informationen aus der
#' Zukunft.
#'
#' Ein Wert gilt ab \code{Referenzdatum + lag} (bzw. ab seinem
#' Veroeffentlichungsdatum \code{release}) bis zum naechsten verfuegbaren
#' Wert (Stufenfunktion); davor ist das Ergebnis NA. Seit 1.7.0 gilt ohne
#' \code{lag} und \code{release} ein Kalendermonat Verzug (mit Hinweis; bis
#' 1.6.6 \code{lag = 0}, also ab dem Referenzdatum, ein Blick in die Zukunft). Die Umrechnung
#' (\code{transform}) erfolgt auf der Makroreihe selbst, vor der Zuordnung.
#' Das Ergebnis eignet sich z. B. fuer Bedingungen in [tactical_rules()]
#' (\code{"inflation > 3"}) oder als Preisindex fuer [series_deflate()].
#'
#' @param data Datumsvektor oder data.frame mit Spalte \code{date} (z. B. aus
#'   [series_align()]).
#' @param macro \code{data.frame(date, value)} (es zaehlt die erste
#'   numerische Spalte; fehlt \code{date}, gilt die erste Spalte als Datum)
#'   oder benannter numerischer Vektor mit Datumsnamen. \code{date} ist der
#'   Referenzzeitpunkt (z. B. Monatsanfang des Referenzmonats).
#' @param name Name der neuen Spalte, wenn \code{data} ein data.frame ist
#'   (Standard \code{"macro"}); seit 1.6.4 darf es keine Spalte von \code{data} sein.
#' @param lag Veroeffentlichungsverzug als Zahl in Einheiten von
#'   \code{lag_unit} (0 = ab dem Referenzdatum bekannt). Standard
#'   \code{NULL}: seit 1.7.0 ein Kalendermonat mit Hinweis (bis 1.6.6 0);
#'   nicht zusammen mit \code{release}.
#'   Seit 1.6.4 ganze Zahl >= 0 (kein Blick in die Zukunft), hoechstens 36600 Tage bzw. 1200 Monate.
#' @param lag_unit Einheit von \code{lag}: \code{"day"} (Standard;
#'   Kalendertage) oder \code{"month"} (Kalendermonate; der Tag wird auf das
#'   Monatsende begrenzt, z. B. 31.01. + 1 Monat = 29.02. bzw. 28.02.).
#' @param transform \code{"level"} (Standard; Wert unveraendert),
#'   \code{"yoy"} (Veraenderung gegen Vorjahr in Prozent, 2 = 2 %),
#'   \code{"mom"} (gegen Vorperiode in Prozent), \code{"diff"} (absolute
#'   Differenz zur Vorperiode, z. B. Zinsaenderung in Prozentpunkten) oder
#'   \code{"yoy_diff"} (absolute Differenz zum Vorjahr).
#' @param periods Perioden je Jahr der Makroreihe, bestimmt den Abstand fuer
#'   \code{"yoy"} und \code{"yoy_diff"}. Standard \code{NULL} = aus dem
#'   mittleren Datumsabstand geschaetzt (1, 4, 12, 52 oder 252, z. B. 12 fuer
#'   Monatsdaten). Bei 1, 4 und 12 wird der Bezugswert per Datum gesucht
#'   (Vorjahr bzw. Vormonat/-quartal desselben Kalenders; fehlt er, etwa bei
#'   einem fehlenden Monat, ist das Ergebnis NA), sonst per Zeile
#'   (\code{periods} bzw. eine Zeile zurueck).
#'   Seit 1.6.4 ganze Zahl >= 1; ohne Angabe braucht macro mindestens zwei Werte.
#' @param release Seit 1.7.0: Name einer Spalte von \code{macro} mit dem
#'   Veroeffentlichungsdatum je Wert (Datum oder \code{"JJJJ-MM-TT"}, ohne
#'   NA). Dann gilt an jedem Tag der zuletzt veroeffentlichte Wert (as-of auf
#'   dieses Datum), genau statt mit festem Verzug. Standard \code{NULL}.
#' @return Bei Datumsvektor ein numerischer Vektor gleicher Laenge, sonst
#'   \code{data} mit neuer Spalte \code{name} (NA vor dem ersten
#'   bekannten Wert).
#' @seealso [series_align()], [series_deflate()], [tactical_rules()]
#' @examples
#' cpi <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "month", length.out = 36),
#'                   value = 100 * 1.002^(0:35))
#' d <- data.frame(date = seq.Date(as.Date("2021-01-01"), by = "day", length.out = 400))
#' d <- series_align_macro(d, cpi, "inflation", lag = 45, transform = "yoy")
#' head(d[!is.na(d$inflation), ], 3)
#' # Veroeffentlichungsdatum je Wert (hier jeweils der 14. des Folgemonats)
#' cpi$release <- seq.Date(as.Date("2020-02-14"), by = "month", length.out = 36)
#' d <- series_align_macro(d, cpi, "cpi", release = "release")
#' @export
series_align_macro <- function(data, macro, name = "macro", lag = NULL, lag_unit = c("day", "month"),
                        transform = c("level", "yoy", "mom", "diff", "yoy_diff"), periods = NULL, release = NULL) {
  fn <- "series_align_macro"
  .e5_choice(lag_unit, c("day", "month"), fn, "lag_unit")   # Pruefung (Meldung auswahl)
  lag_unit <- match.arg(lag_unit)
  .e5_choice(transform, c("level", "yoy", "mom", "diff", "yoy_diff"), fn, "transform")   # Pruefung (Meldung auswahl)
  transform <- match.arg(transform)
  # seit 1.6.4: data Tabelle mit Datum oder Datumsvektor, name, lag ganze Zahl >= 0 (kein Vorausblick;
  # hoechstens 36600 Tage bzw. 1200 Monate), periods ganze Zahl >= 1
  if (is.data.frame(data)) {
    chk_cols(data, "date", fn); chk_col_nofactor(data, "date", fn)
    chk_name1(name, fn, "name")
    if (name %in% names(data)) chk_stop("spalte_vorhanden", fn, name, "data", "name")
  } else chk_nofactor(data, fn, "data")
  chk_int1(lag, fn, "lag", lo = 0, null_ok = TRUE)
  if (!is.null(lag)) chk_max(lag, if (lag_unit == "day") 36600 else 1200, fn, "lag")
  chk_int1(periods, fn, "periods", lo = 1, null_ok = TRUE)
  # seit 1.7.0 release: Spalte von macro mit dem Veroeffentlichungsdatum je Wert (as-of auf dieses Datum), nicht mit lag
  chk_text1(release, fn, "release", null_ok = TRUE)
  if (!is.null(release)) {
    if (!is.null(lag)) chk_stop("kal.release_lag", fn)
    if (!is.data.frame(macro) || !(release %in% names(macro)) || identical(release, "date") || is.factor(macro[[release]]) ||
        is.numeric(macro[[release]]))
      chk_stop("kal.release", fn, release)
  }
  m <- .dp_frame(macro, "macro", fn, extra = release); v <- m[[2]]; md <- m$date
  if (!is.null(release) && anyNA(m$.extra)) chk_stop("kal.release", fn, release)
  if (is.null(periods) && nrow(m) < 2L) chk_stop("e5.makro_kurz", fn)
  # seit 1.7.0 ohne lag und release ein Kalendermonat Verzug mit Hinweis (bis 1.6.6 lag = 0)
  if (is.null(lag) && is.null(release)) {
    lag <- 1; lag_unit <- "month"
    message(chk_msg("kal.macro_lag", fn))
  }
  if (is.null(lag)) lag <- 0
  p <- if (is.null(periods)) 0 else as.integer(periods)
  dates <- .to_date(if (is.data.frame(data)) data$date else data, "series_align_macro: data")
  # seit 1.7.0 im Kern (sl_kal_macro, core/slc_kon_kal.cpp): periods 0 = aus den Datumsabstaenden; Vorperiode und Vorjahr
  # per Datum bei 1, 4, 12 Perioden, sonst per Zeile; verfuegbar ab md + lag Tage bzw. Kalendermonate (auf das Monatsende
  # begrenzt); vor dem ersten bekannten Wert NA
  out <- .Call(C_sl_kal_macro, as.numeric(md), v, if (is.na(p)) 9e15 else as.double(p),
               match(transform, c("level", "yoy", "mom", "diff", "yoy_diff")) - 1L, as.double(lag),
               if (lag_unit == "day") 0L else 2L, as.numeric(dates), if (!is.null(release)) as.numeric(m$.extra))
  if (is.data.frame(data)) { data[[name]] <- out; return(data) }
  out
}

#' Waehrung umrechnen
#'
#' Rechnet Kursspalten eines data.frames tageweise mit einem Wechselkurs in
#' eine andere Waehrung um, z. B. einen US-Index in USD nach EUR, bevor er in
#' [simulation()] geht. Erwartet wird ein data.frame mit Spalte `date` und
#' Kursniveaus (z. B. aus [series_align()]). Je Zeile wird der Kurs durch
#' den Wechselkurs geteilt (\code{"divide"}) oder mit ihm multipliziert
#' (\code{"multiply"}); eine Kurssicherung wird nicht abgebildet.
#'
#' @param data data.frame mit Spalte \code{date} und den Kursspalten.
#' @param columns Zeichenvektor der umzurechnenden Spalten.
#' @param fx Wechselkurs als Niveau: Spaltenname in \code{data} (NA per
#'   LOCF gefuellt), \code{data.frame(date, value)} (Stufenfunktion: Wert gilt
#'   ab seinem Datum bis zum naechsten; vor dem ersten Datum gilt der erste
#'   Wert), benannter Vektor mit Datumsnamen, Vektor der Laenge
#'   \code{nrow(data)} oder Skalar (fester Kurs). Alle Werte muessen positiv
#'   sein.
#' @param method \code{"divide"} (Standard; Wechselkurs als Fremdwaehrung je
#'   Zielwaehrung, z. B. USD-Index mit EURUSD = USD je EUR in EUR umrechnen)
#'   oder \code{"multiply"} (Wechselkurs als Zielwaehrung je Fremdwaehrung).
#' @param suffix Endung fuer neue Spalten (z. B. \code{"_eur"}); Standard
#'   \code{NULL} = die Spalten in \code{columns} werden ueberschrieben.
#' @return \code{data} mit umgerechneten (bzw. zusaetzlichen) Spalten.
#'   Seit 1.6.5 ergibt eine Stufentabelle als \code{fx}, die erst nach dem ersten Datentag beginnt, eine Warnung (davor gilt ihr erster Wert).
#' @seealso [series_align()], [series_deflate()]
#' @examples
#' d <- data.frame(date = seq.Date(as.Date("2024-01-01"), by = "day", length.out = 5),
#'                 sp500_usd = c(4700, 4710, 4690, 4720, 4730),
#'                 eurusd = c(1.10, 1.11, 1.10, 1.09, 1.10))
#' series_convert_currency(d, "sp500_usd", fx = "eurusd", suffix = "_eur")
#' # Wechselkurs als Stufenfunktion (gilt ab dem jeweiligen Datum)
#' fx <- data.frame(date = as.Date(c("2024-01-01", "2024-01-03")), value = c(1.10, 1.05))
#' series_convert_currency(d, "sp500_usd", fx = fx)
#' @export
series_convert_currency <- function(data, columns, fx, method = c("divide", "multiply"), suffix = NULL) {
  fn <- "series_convert_currency"
  .e5_choice(method, c("divide", "multiply"), fn, "method")   # Pruefung (Meldung auswahl)
  method <- match.arg(method)
  # seit 1.6.4: Tabelle, Spaltennamen, Zahlenspalten, fx kein Faktor, suffix Text
  chk_df(data, fn, "data")
  .e5_names(columns, fn, "columns")
  chk_text1(suffix, fn, "suffix", null_ok = TRUE)
  miss <- setdiff(columns, names(data))
  if (length(miss)) stop(chk_msg("a.m_series_convert_currency", paste0("'", miss, "'", collapse = ", "), paste(names(data), collapse = ", ")))
  .e5_numcols(data, columns, fn)
  chk_nofactor(fx, fn, "fx")
  if (is.character(fx) && length(fx) == 1L && fx %in% names(data)) .e5_numcols(data, fx, fn)
  # seit 1.7.0 Lueckenregel: Kurs vor seinem ersten Datum bzw. Wert NA (Ergebnis dort NA; bis 1.6.6 der erste Wert, mit
  # Warnung, als Spalte still rueckwaerts gefuellt)
  .step_start_warn(fx, data, fn, "fx", vorher = FALSE)   # seit 1.6.5
  f <- .resolve_series(fx, data, "fx", vorher = FALSE)
  bad <- which(!is.na(f) & (!is.finite(f) | f <= 0))
  if (length(bad)) stop(chk_msg("m.series_convert_currency", length(bad), bad[1]))
  for (k in columns) {
    nm <- if (is.null(suffix)) k else paste0(k, suffix)
    data[[nm]] <- .Call(C_sl_kal_umrechnen, as.numeric(data[[k]]), f, if (method == "divide") 0L else 1L, 0)   # seit 1.7.0 im Kern
  }
  data
}

#' Reale Werte ueber einen Preisindex
#'
#' Rechnet nominale Kurs- oder Wertspalten in reale Werte (Kaufkraft des
#' Bezugsdatums) um: \eqn{real_t = nominal_t \cdot cpi_b / cpi_t} mit der
#' Bezugszeile \eqn{b}.
#' Erwartet wird ein data.frame mit Spalte `date` und einem Preisindex als
#' Niveau (z. B. Verbraucherpreisindex), keine Inflationsrate. Die realen
#' Spalten kommen als neue Spalten hinzu und koennen wie Kursspalten in
#' [simulation()] oder [result_analysis()] verwendet werden; fuer die reale
#' Auswertung fertiger Ergebnisse hat [result_analysis()] ein eigenes
#' Argument \code{inflation}.
#'
#' @param data data.frame mit Spalte \code{date} und den Spalten aus
#'   \code{columns}.
#' @param columns Zeichenvektor der Spalten, die deflationiert werden.
#' @param cpi Preisindex-Niveau: Spaltenname in \code{data} (NA per LOCF
#'   gefuellt; z. B. mit [series_align_macro()] und Veroeffentlichungsverzug
#'   vorbereitet), \code{data.frame(date, value)} (Stufenfunktion: Wert gilt
#'   ab seinem Datum), benannter Vektor mit Datumsnamen oder Vektor der
#'   Laenge \code{nrow(data)}. Vor dem ersten bekannten Wert wird nicht
#'   zurueckgefuellt: Die realen Werte dieser Zeilen sind NA (mit Hinweis).
#' @param base_date Bezugsdatum, an dem real = nominal (Date oder
#'   \code{"JJJJ-MM-TT"}; verwendet wird die Zeile mit dem naechstgelegenen
#'   Datum; dort muss der Preisindex bekannt sein). Standard \code{NULL} =
#'   erste Zeile mit bekanntem Preisindex.
#' @param suffix Endung fuer die neuen Spalten (Standard \code{"_real"}).
#' @return \code{data} mit zusaetzlichen realen Spalten
#'   \code{paste0(columns, suffix)}.
#'   Seit 1.6.5 muss der Preisindex endliche Werte > 0 haben und \code{suffix} darf nicht leer sein (sonst Fehler).
#' @seealso [series_align_macro()], [series_convert_currency()], [result_analysis()]
#' @examples
#' cpi <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "month", length.out = 36),
#'                   value = 100 * 1.003^(0:35))
#' d <- data.frame(date = seq.Date(as.Date("2021-01-01"), by = "day", length.out = 400),
#'                 depot = 10000 * 1.0002^(0:399))
#' # CPI mit einem Monat Veroeffentlichungsverzug auf den Tageskalender legen
#' d <- series_align_macro(d, cpi, "cpi", lag = 1, lag_unit = "month")
#' d <- series_deflate(d, "depot", cpi = "cpi")
#' tail(d, 3)
#' @export
series_deflate <- function(data, columns, cpi, base_date = NULL, suffix = "_real") {
  fn <- "series_deflate"
  # seit 1.6.4: Tabelle mit date, Spalten vorhanden und numerisch, cpi kein Faktor, base_date
  # Datum, suffix nicht leerer Text
  chk_df(data, fn, "data")
  chk_cols(data, "date", fn); chk_col_nofactor(data, "date", fn)
  .e5_names(columns, fn, "columns")
  chk_cols(data, columns, fn)
  .e5_numcols(data, columns, fn)
  chk_nofactor(cpi, fn, "cpi")
  if (is.character(cpi) && length(cpi) == 1L && cpi %in% names(data)) .e5_numcols(data, cpi, fn)
  base_date <- chk_date1(base_date, fn, "base_date", null_ok = TRUE)
  chk_text1(suffix, fn, "suffix")
  if (!nzchar(suffix)) chk_stop("name", fn, "suffix")   # seit 1.6.5 (bis 1.6.4 ueberschrieb "" die Spalten)
  dts <- .to_date(data$date, "series_deflate: data$date")
  c0 <- .cpi_level(cpi, data, dts, "cpi")
  # seit 1.6.5: Preisindex endlich und > 0 (bis 1.6.4 Inf bzw. negatives Vorzeichen ohne Meldung)
  bad <- which(!is.na(c0) & (is.infinite(c0) | c0 <= 0))
  if (length(bad)) chk_stop("a.werte_positiv", fn, "cpi", bad[1])
  # erste Zeile mit Preisindex und Bezugszeile (which.min des Abstands zu base_date) seit 1.7.0 im Kern (research_vec op
  # 59 Art 6; 0 = keine)
  bd <- if (!is.null(base_date)) .to_date(base_date, "base_date")
  z <- .da_rv(6, c(c0, as.numeric(dts), as.numeric(bd)), c(length(c0), length(bd)), 2)
  k1 <- z[1]; b <- z[2]
  if (k1 == 0) stop(chk_msg("a.m_series_deflate"))
  if (k1 > 1) message(sprintf("Hinweis: series_deflate: Preisindex erst ab %s bekannt; %d Zeilen davor bleiben NA.",
                              format(dts[k1]), k1 - 1L))
  if (is.na(c0[b])) stop(chk_msg("a.m_series_deflate_2", format(dts[b]), format(dts[k1])))
  for (k in columns) data[[paste0(k, suffix)]] <- .Call(C_sl_kal_umrechnen, as.numeric(data[[k]]), c0, 2L, c0[b])   # seit 1.7.0 im Kern
  data
}

#' Preisindex-Niveau je Zeile; vor dem ersten bekannten Wert NA (kein Rueckwaertsfuellen)
#' @keywords internal
#' @noRd
.cpi_level <- function(cpi, data, dts, what) {
  if (is.character(cpi) && length(cpi) == 1L) {
    if (!cpi %in% names(data)) stop(chk_msg("a.m_cpi_level", what, cpi))
    v0 <- as.numeric(data[[cpi]])
    ok <- which(!is.na(v0))
    .cpi_end_warn(if (length(ok)) dts[max(ok)], dts, what)
    return(.Call(C_sl_kal_spalte, v0, 1L, 2L))   # seit 1.7.0 Rolle stufe (sl_kal_spalte), LOCF mit fuehrenden NA
  }
  # seit 1.6.4 zuerst .resolve_series: lehnt fehlende Daten ab, bevor min() ueber lauter NA warnt
  v <- .resolve_series(cpi, data.frame(date = dts), what)
  fd <- last <- NULL
  if (is.data.frame(cpi)) {
    dcol <- if ("date" %in% names(cpi)) "date" else names(cpi)[1]
    fd <- .to_date(cpi[[dcol]], sprintf("%s: Datum", what))
  } else if (is.numeric(cpi) && !is.null(names(cpi)) &&
             all(!is.na(suppressWarnings(as.Date(names(cpi), optional = TRUE))))) {
    fd <- as.Date(names(cpi))
  }
  if (!is.null(fd)) {
    # seit 1.7.0 im Kern (research_vec op 59 Art 7): vor dem ersten Datum des Preisindex NA (Tage ohne NA, min und max
    # wie min(fd, na.rm = TRUE) bzw. max()), letztes Datum fuer die Warnung
    n <- length(v)
    z <- .da_rv(7, c(v, as.numeric(dts), as.numeric(fd)), c(n, length(fd)), n + 2L)
    v <- z[seq_len(n)]; last <- .Date(z[n + 2L])
  }
  .cpi_end_warn(last, dts, what)
  v
}

# Preisindex endet mehr als 92 Tage vor dem letzten Datum der Reihe: Warnung, danach gilt sein letzter Stand (seit 1.6.5;
# Preisindizes erscheinen mit Verzug, darunter still)
.cpi_end_warn <- function(last, dts, what) {
  if (is.null(last) || !length(dts) || all(is.na(dts))) return(invisible(NULL))
  d1 <- max(dts, na.rm = TRUE)
  gap <- as.numeric(d1) - as.numeric(last)
  if (is.finite(gap) && gap > 92)
    warning(chk_msg("e.preisindex_ende", what, format(as.Date(last)), sprintf("%.0f", gap), format(as.Date(d1))),
            call. = FALSE)
  invisible(NULL)
}

#' Reihen verketten (Proxy -> Index -> Fonds)
#'
#' Verbindet mehrere Reihen renditebasiert zu einer langen Historie. Die erste
#' Reihe hat Vorrang: Wo sie vorliegt, wird sie unveraendert uebernommen. Davor
#' (und in ihren Luecken) werden die Tagesrenditen der naechsten verfuegbaren
#' Reihe verkettet, usw. Typisch: Fonds, dann zurueckgerechneter Fonds aus
#' [backcast()], dann ein Proxy-Index.
#'
#' Alle Reihen muessen Niveaus (Kurse, Indexstaende) sein, keine Renditen;
#' das Niveau der Kette richtet sich nach der ersten Reihe. Vor dem Start
#' der ersten Reihe wird rueckwaerts verkettet, solange Renditen vorliegen.
#' Das Ergebnis laesst sich als Kursspalte in [simulation()] oder als
#' \code{data.frame(date, value)} in [result_analysis()] verwenden.
#'
#' @param ... Mindestens zwei benannte Reihen in Prioritaetsreihenfolge,
#'   entweder alle als numerische Vektoren gleicher Laenge (z. B. Spalten
#'   eines gemeinsamen data.frames; dann \code{dates} angeben) oder alle als
#'   \code{data.frame(date, value)} (sie werden mit [series_align()] und
#'   \code{range = "all"} auf Kalendertage gelegt und per LOCF gefuellt).
#'   Bei data.frames gelten Folgen von mehr als 4 Kalendertagen (laenger als
#'   ein langes Wochenende), an denen die erste Reihe nur gefuellt ist,
#'   waehrend eine andere Reihe echte Kurse hat, als Luecken der ersten Reihe
#'   und werden mit den Renditen der naechsten Reihe verkettet. Kuerzere
#'   Folgen (Wochenenden und Feiertage einer Handelstagsreihe, auch wenn die
#'   naechste Reihe Kalendertagswerte hat) und Tage ohne echte Kurse aller
#'   Reihen behalten den letzten Wert der ersten Reihe (LOCF); deren
#'   Bewegung in der naechsten Reihe geht am folgenden Handelstag der ersten
#'   Reihe ein.
#' @param dates Datumsvektor, wenn Vektoren uebergeben werden (sonst
#'   ignoriert).
#'   Seit 1.6.4 muessen alle Vektoren so lang wie dates sein.
#' @return data.frame mit \code{date}, \code{value} (verkettete Reihe) und
#'   \code{source}: Name der Reihe, deren Wert (erste Reihe) bzw. Rendite vom
#'   Vortag auf diesen Tag verwendet wurde (NA, wo keine Rendite vorliegt,
#'   z. B. in der ersten Zeile).
#' @seealso [series_align()], [backcast()], [index_total_return()],
#'   [series_check()]
#' @examples
#' set.seed(1)
#' proxy <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = 1500))
#' proxy$value <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01))
#' fonds <- proxy[proxy$date >= as.Date("2012-01-01"), ]
#' fonds$value <- 0.5 * fonds$value      # anderes Kursniveau
#' lang <- series_splice(fonds = fonds, proxy = proxy)
#' head(lang, 3)
#' table(lang$source)
#' @export
series_splice <- function(..., dates = NULL) {
  src <- list(...)
  fn <- "series_splice"
  if (length(src) < 2 || is.null(names(src)) || any(names(src) == "")) stop(chk_msg("m.series_splice"))
  # seit 1.6.4: Vektoren numerisch und gleich lang wie dates (bis 1.6.3 recycelte R mit Warnung)
  if (!all(vapply(src, is.data.frame, TRUE))) {
    if (is.null(dates)) stop(chk_msg("a.m_series_splice"))
    chk_nofactor(dates, fn, "dates")
    for (k in names(src)) {
      chk_nofactor(src[[k]], fn, k); .e5_numvec(src[[k]], fn, k)
      if (!is.null(dim(src[[k]]))) chk_stop("zahlen", fn, k)
      chk_len(src[[k]], length(dates), fn, k)
    }
  }
  Fl <- NULL
  # seit 1.6.5: je Reihe mindestens eine Zeile (bis 1.6.4 Rohfehler "missing value where TRUE/FALSE needed")
  if (all(vapply(src, is.data.frame, TRUE))) {
    for (k in names(src)) if (!nrow(src[[k]])) chk_stop("zeilen_keine", fn, sprintf("'%s'", k))
  } else if (!length(dates)) chk_stop("zeilen_keine", fn, "dates")
  if (all(vapply(src, is.data.frame, TRUE))) {
    al <- do.call(series_align, c(src, list(range = "all")))
    # Quelle mit mehreren Wertspalten: series_align benennt sie nicht nach der Quelle (seit 1.6.4 eigene Meldung in
    # allen drei Sprachen; bis 1.6.3 "undefined columns selected")
    for (k in names(src)) if (!k %in% names(al)) chk_stop("ut3.splice_spalte", fn, k)
    dates <- al$date; V <- as.matrix(al[, names(src)])
    Fl <- attr(al, "filled")[, names(src), drop = FALSE]       # per LOCF gefuellte Tage (keine echten Werte)
  } else {
    if (is.null(dates)) stop(chk_msg("a.m_series_splice"))
    V <- do.call(cbind, lapply(src, as.numeric)); colnames(V) <- names(src)
  }
  # seit 1.6.5: Werte endlich und > 0 oder NA (bis 1.6.4 ungeprueft verkettet, z. B. Inf im Ergebnis)
  for (j in seq_len(ncol(V))) {
    bad <- which(!is.na(V[, j]) & (is.infinite(V[, j]) | V[, j] <= 0))
    if (length(bad)) chk_stop("a.werte_positiv_datum", fn, sprintf("'%s'", colnames(V)[j]),
                              format(.to_date(dates, "series_splice: dates")[bad[1]]))
  }
  # seit 1.7.0 im Kern (sl_kal_splice, core/slc_kon_kal.cpp): Luecken der ersten Reihe (mehr als 4 gefuellte Kalendertage, an
  # denen eine andere Reihe echte Werte hat) mit der Rendite der ersten Reihe mit endlicher Rendite verketten, vor dem
  # Start der ersten Reihe rueckwaerts, solange Renditen vorliegen
  # seit 1.7.0 dieselbe Lueckenregel fuer alle Quellen; Hinweis, wenn die Vorgeschichte trotz anderer Quellen NA bleibt
  sp <- .Call(C_sl_kal_splice, V, Fl)
  if (sp[[3]] == 0) stop(chk_msg("a.m_series_splice_2"))
  if (sp[[3]] > 1 && ncol(V) > 1) {
    vor <- seq_len(sp[[3]] - 1)
    nv <- sum(is.na(sp[[1]][vor]) & rowSums(!is.na(V[vor, -1, drop = FALSE])) > 0)
    if (nv > 0) message(chk_msg("kal.splice_vor", nv, names(src)[1]))
  }
  srcname <- ifelse(sp[[2]] == 0L, NA, names(src)[pmax(sp[[2]], 1L)])
  names(srcname) <- names(V[, 1])                            # wie bis 1.6.6 (eine Zeile: Name der ersten Reihe)
  data.frame(date = .to_date(dates, "series_splice: dates"), value = sp[[1]], source = srcname, stringsAsFactors = FALSE)
}

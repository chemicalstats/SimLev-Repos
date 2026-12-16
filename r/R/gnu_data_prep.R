# =============================================================================
#  gnu_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .sl_arg()
#   .e5_numvec()
#   .sl_sort_rows()
#   .sl_zeilen()
#   .sl_zurueck()
#   .ROLLEN  Rollen einer Spalte (seit 1.7.0): Codes wie SL_ROLLE_* in core/slc_gka_kal.h
#   .sl_rolle()  Rolle einer Spalte: "kurs", "stufe", "ereignis" oder NA (keine Angabe)
#   .DATE_RX
#   .to_date()
#   .sl_rollen()
#   .sl_sort_date()
# =============================================================================

# Auswahl wie match.arg mit Paketmeldung (seit 1.7.0): gueltige Werte genau wie match.arg, jede Ablehnung mit der
# Meldung auswahl (Funktion, Argument, alle Werte); ohne choices gilt der Standardwert des Arguments der rufenden
# Funktion (wie match.arg). Gleiche Regel: _match_arg(..., fn=) in Python, _match_arg(...; fn =) in Julia
.sl_arg <- function(arg, fn, choices) {
  nm <- as.character(substitute(arg))
  if (missing(choices)) {
    sp <- sys.parent()
    choices <- eval(formals(sys.function(sp))[[nm]], envir = sys.frame(sp))
  }
  tryCatch(match.arg(arg, choices),
           error = function(e) chk_stop("auswahl", fn, nm, paste0("\"", choices, "\"", collapse = ", ")))
}

# Zahlenvektor wie chk_numvec; ein Vektor nur aus NA (in R logisch) gilt wie in Python/Julia (NA_real_) als
# Zahlenvektor mit NA (fuer Vektoren)
.e5_numvec <- function(x, fn, arg) {
  if (is.logical(x) && length(x) >= 1L && all(is.na(x))) return(invisible(x))
  chk_numvec(x, fn, arg)
}

# Tabelle nach Datum ordnen (seit 1.7.0 eine Regel fuer alle Funktionen mit Tabelle und Spalte date, wie simulation()):
# ist das Datum lesbar, ohne NA und nicht aufsteigend, werden die Zeilen stabil aufsteigend sortiert (Hinweis
# bs.sortiert; Attribut filled mit den Zeilen, automatische Zeilennamen neu); sonst bleibt data unveraendert, und die
# Pruefungen danach melden fehlende Spalte, NA oder nicht lesbaren Text wie bisher. Gleiche Regel: _sl_sort_date in
# python/simlev/_kon_data_prep.py und julia/src/gnu_data_prep.jl
.sl_sort_rows <- function(data, fn) {
  keine <- list(data = data, o = NULL)
  if (!is.data.frame(data) || nrow(data) < 2L || !("date" %in% names(data)) || is.factor(data$date)) return(keine)
  d <- tryCatch(.to_date(data$date, "date"), error = function(e) NULL)
  if (is.null(d) || anyNA(d) || !is.unsorted(d)) return(keine)
  message(chk_msg("bs.sortiert", fn))
  o <- order(d)
  list(data = .sl_zeilen(data, o), o = o)
}
# Zeilen einer Tabelle in der Folge i (Attribut filled mit, automatische Zeilennamen neu, sonstige Attribute bleiben)
.sl_zeilen <- function(x, i) {
  a <- attributes(x); f <- a$filled; auto <- .row_names_info(x) < 0L
  y <- x[i, , drop = FALSE]
  if (auto) rownames(y) <- NULL
  for (nm in setdiff(names(a), c("names", "row.names", "class", "filled"))) attr(y, nm) <- a[[nm]]
  if (is.matrix(f) && nrow(f) == length(i)) attr(y, "filled") <- f[i, , drop = FALSE]
  y
}
# Ergebnis je Zeile zurueck in die Zeilenfolge der Eingabe (o aus .sl_sort_rows; NULL = nicht sortiert): Vektor,
# Matrix, Tabelle oder Liste solcher Teile (z. B. buy/sell) der Laenge length(o); Attribute bleiben. Seit 1.7.0: Ergebnisse
# je Zeile von data (Signale, Indikatoren, series_trading_days, momentum_score, series_leverage, index_*) passen so
# zur Tabelle des Aufrufs; gleiche Regel in Python und Julia (_sl_zurueck)
.sl_zurueck <- function(x, o) {
  if (is.null(o)) return(x)
  n <- length(o); inv <- integer(n); inv[o] <- seq_len(n)
  if (is.data.frame(x)) return(if (nrow(x) == n) .sl_zeilen(x, inv) else x)
  if (is.matrix(x)) {
    if (nrow(x) != n) return(x)
    y <- x; y[] <- x[inv, , drop = FALSE]
    if (!is.null(rownames(x))) rownames(y) <- rownames(x)[inv]
    return(y)
  }
  if (is.list(x)) {
    for (k in seq_along(x)) if (!is.null(x[[k]])) x[[k]] <- .sl_zurueck(x[[k]], o)
    return(x)
  }
  if (is.atomic(x) && length(x) == n) {
    y <- x; y[] <- x[inv]
    if (!is.null(names(x))) names(y) <- names(x)[inv]
    # Attribute je Zeile (z. B. duration und convexity von index_bond) mit den Zeilen
    for (nm in setdiff(names(attributes(x)), c("names", "class", "dim", "dimnames"))) {
      a <- attr(x, nm)
      if (is.atomic(a) && is.null(dim(a)) && length(a) == n) attr(y, nm) <- a[inv]
    }
    return(y)
  }
  x
}

# Rollen einer Spalte (seit 1.7.0): Codes wie SL_ROLLE_* in core/slc_gka_kal.h
.ROLLEN <- c(kurs = 0L, stufe = 1L, ereignis = 2L)

# Rolle einer Spalte: "kurs", "stufe", "ereignis" oder NA (keine Angabe)
.sl_rolle <- function(data, col) {
  r <- .sl_rollen(data)
  if (col %in% names(r)) r[[col]] else NA_character_
}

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

.sl_sort_date <- function(data, fn) .sl_sort_rows(data, fn)$data

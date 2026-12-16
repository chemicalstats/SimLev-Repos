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

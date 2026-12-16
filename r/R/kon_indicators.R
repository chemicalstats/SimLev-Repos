# =============================================================================
#  kon_indicators.R  --  Indikatorbibliothek (Teil)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   series_trading_days()
# Ohne eigene Bindung (kein .Call, keine Funktion aus simlev._ext).
# =============================================================================


#' Handelstage einer Kursspalte
#'
#' Siehe die Hilfeseite \code{series_trading_days}.
#' @export
series_trading_days <- function(data, column, trading_days = c("auto", "filled", "all")) {
  fn <- "series_trading_days"
  chk_df(data, fn, "data")
  chk_name1(column, fn, "column")
  chk_cols(data, c("date", column), fn)
  .e5_numcols(data, column, fn)
  trading_days <- if (identical(trading_days, c("auto", "filled", "all"))) "auto" else trading_days
  chk_choice(trading_days, fn, "trading_days", c("auto", "filled", "all"))
  nr <- nrow(data)
  if (!nr) return(logical(0))
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(series_trading_days(s$data, column, trading_days), s$o))
  day <- as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date")))
  xv <- as.numeric(data[[column]])
  .ind_spalte_maske(fn, column, xv, data, day, trading_days)$mask
}

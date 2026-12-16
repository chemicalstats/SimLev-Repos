# =============================================================================
# Bausteine fuer simulation()
# =============================================================================
#   dca_plan(value, span, days, unit, anchor, start, skip, fill_deficits)          -> dca
#
# Diese Datei enthaelt:
#   print.SimLevDcaPlan()


# ── dca_plan ──────────────────────────────────────────────────────────────────

#' Sparplan fuer simulation()
#' @export
#' @noRd
dca_plan <- function(value, span, days = NULL, unit = c("month", "quarter", "year"), anchor = c("start", "end"),
                     start = NULL, skip = FALSE, fill_deficits = FALSE, drawdown = c("twr_index", "worth")) {
  who <- "dca_plan"
  if (missing(value)) value <- NULL
  if (missing(span)) span <- NULL
  .one <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
  if (!.one(value) || value <= 0)
    chk_stop("a.m_one", who)
  days <- .blk_days(who, days)
  unit <- .sl_arg(unit, "dca_plan"); anchor <- .sl_arg(anchor, "dca_plan")
  # seit 1.6.4 Obergrenze; eine Meldung (ganz_bis) statt zweier Formen
  chk_int1(span, who, "span", lo = 1, hi = .blk_span_max(unit))
  .blk_start(who, start)
  .blk_lgl(who, skip, "skip"); .blk_lgl(who, fill_deficits, "fill_deficits")
  # seit 1.7.0: Grundlage der Drawdowns; Feld nur, wenn nicht der Standard (sonst derselbe Baustein wie bis 1.6.6)
  drawdown <- .sl_arg(drawdown, "dca_plan")
  structure(c(list(value = value, span = span, days = days, unit = unit, anchor = anchor, start = start, skip = skip,
                   fill_deficits = fill_deficits), if (drawdown != "twr_index") list(drawdown = drawdown)),
            class = "SimLevDcaPlan")
}

#' @export
#' @noRd
print.SimLevDcaPlan <- function(x, ...) {
  .blk_print("Sparplan (dca_plan)",
             c(list("Betrag" = sprintf("%s EUR je Termin", .blk_fmt(x$value)),
                    "Termine" = .blk_sched_text(x$span, x$unit, x$days, x$anchor),
                    "Bezugsdatum" = .blk_start_text(x$start),
                    "Erster Simulationstag" = if (isTRUE(x$skip)) "ausgelassen" else "mit Termin",
                    "Verteilung" = if (isTRUE(x$fill_deficits)) "zuerst Wert-Defizite auff\u00fcllen, Rest nach Strategie-Gewichten"
                                   else "nach Strategie-Gewichten"),
               # seit 1.7.0: nur, wenn nicht der Standard (zeitgewichteter Wertindex)
               if (identical(x$drawdown, "worth")) list("Drawdowns" = "auf dem Depotwert (mit Einzahlungen)")))
  invisible(x)
}

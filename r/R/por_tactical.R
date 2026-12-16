# =============================================================================
#  por_tactical.R  —  Taktische Allokation ueber zeitvariable Zielgewichte
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .period_last()
#   .hold_rows()
#   print.SimLevWeights()
#   plot.SimLevWeights()
# .Call-Huellen: src/b_gka.cpp (C_sl_kal_hold, C_sl_kal_period_last), registriert in src/init.cpp; Rechnung in
#   slc_gka_kal.cpp, slc_gka_kal.h (Kopien von core/).
# =============================================================================


.period_last <- function(dates, every) {
  u <- if (is.character(every) && length(every) == 1L) match(every, c("day", "week", "month", "quarter", "year"))
  if (!length(u) || is.na(u)) stop(chk_msg("b2b.m_period_last"))
  .Call(C_sl_kal_period_last, as.vector(as.double(unclass(dates))), u - 1L)
}

#' Werte an Entscheidungszeilen bis zur naechsten Entscheidung halten (seit 1.7.0 im Kern sl_kal_hold)
#' @keywords internal
#' @noRd
.hold_rows <- function(n, rows, M) {
  M <- as.matrix(M); storage.mode(M) <- "double"
  out <- .Call(C_sl_kal_hold, as.double(n), as.double(rows), M)
  dimnames(out) <- list(NULL, colnames(M))
  out
}

#' @export
print.SimLevWeights <- function(x, ...) {
  # seit 1.6.5: ohne Spalte date oder ohne Zeilen der Tabellendruck wie in Python (bis 1.6.4 "NULL bis NULL"
  # ohne erste Gewichtsspalte bzw. Inf/-Inf mit Warnungen)
  if (!"date" %in% names(x) || !nrow(x)) { print(as.data.frame(unclass(x), stringsAsFactors = FALSE)); return(invisible(x)) }
  W <- as.matrix(x[, -1, drop = FALSE])
  ch <- rowSums(abs(W[-1, , drop = FALSE] - W[-nrow(W), , drop = FALSE])) > 1e-9
  cat(sprintf("SimLev-Zielgewichte (%s): %d Tage, %s bis %s, %d Wechsel\n", attr(x, "source") %||% "",
              nrow(x), format(x$date[1]), format(x$date[nrow(x)]), sum(ch)))
  m <- rbind(Mittel = colMeans(W), Min = apply(W, 2, min), Max = apply(W, 2, max), Zuletzt = W[nrow(W), ])
  print(round(100 * m, 1))
  st <- attr(x, "state")
  if (!is.null(st)) cat(sprintf("\nVolatilit\u00e4tsphasen (Anteil der Tage): niedrig %.0f %%, normal %.0f %%, hoch %.0f %%\n",
                                100 * mean(st == -1L), 100 * mean(st == 0L), 100 * mean(st == 1L)))
  invisible(x)
}

#' @export
plot.SimLevWeights <- function(x, main = "Zielgewichte", ...) {
  W <- as.matrix(x[, -1, drop = FALSE]); d <- x$date
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(3.6, 4.2, 2.6, 7), mgp = c(2.4, 0.6, 0), las = 1, cex.axis = 0.85, xpd = FALSE)
  cols <- grDevices::colorRampPalette(c("#2C6E9B", "#3E8E5A", "#C49A2C", "#B5562B", "#8A5BA8", "#4A4A4A"))(ncol(W))
  graphics::plot(range(d), c(0, 1), type = "n", xlab = "", ylab = "Gewicht", main = main, ...)
  cum <- cbind(0, matrix(t(apply(W, 1, cumsum)), nrow = nrow(W)))   # seit 1.6.5: auch bei einer Spalte
  for (j in seq_len(ncol(W)))
    graphics::polygon(c(d, rev(d)), c(cum[, j + 1], rev(cum[, j])), col = cols[j], border = NA)
  graphics::par(xpd = TRUE)
  graphics::legend(graphics::par("usr")[2], 1, colnames(W), fill = cols, bty = "n", cex = 0.8, border = NA)
  invisible(x)
}

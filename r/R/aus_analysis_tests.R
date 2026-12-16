# =============================================================================
#  aus_analysis_tests.R  —  Signal-Analyse, statistische Tests, Heatmaps
# -----------------------------------------------------------------------------
#  result_heatmap()     annualisierte (reale) Renditen je Startjahr und
#                       Haltedauer
#
# Diese Datei enthaelt:
#   print.SimLevHeatmap()
#   plot.SimLevHeatmap()
# =============================================================================


#' Renditen je Startjahr und Haltedauer
#'
#' Annualisierte Renditen fuer jede Kombination aus Startjahr und
#' Haltedauer (wie die Heatmaps von Portfolio Charts), wahlweise real. Zeigt
#' auf einen Blick, wie stark das Ergebnis vom Einstiegszeitpunkt abhaengt.
#'
#' Grundlage sind die Werte am letzten verfuegbaren Tag jedes Kalenderjahrs.
#' Beginnt die Reihe am 1. Januar, ist der erste Wert der Startwert des
#' ersten Jahres; sonst beginnt die Tabelle mit dem ersten vollen Jahr (bei
#' Handelstagsdaten ohne Wert vom 01.01. also mit dem zweiten). Ein
#' unvollstaendiges letztes Kalenderjahr entfaellt (frueher wurde es wie ein
#' volles Jahr annualisiert); als vollstaendig gilt es, wenn das Datenende
#' um weniger als die groesste Zeilenluecke der Reihe (hoechstens 7 Tage)
#' vor dem 31.12. liegt, bei Handelstagen also z. B. der 30.12., bei
#' taeglichen Kalenderdaten nur der 31.12.
#' Die Daten werden nach Datum sortiert, doppelte Daten wie in
#' [result_analysis()] behandelt.
#' Seit 1.6.5 zaehlt die Haltedauer in Kalenderjahren: fehlt ein Kalenderjahr in den Daten, bleiben die Zellen,
#' die es als Start- oder Endjahr brauchen, leer (bis 1.6.4 zaehlten die Zeilen der Jahresend-Tabelle). Bei groben
#' Daten (mittlerer Zeilenabstand ueber 7 Tage, z. B. Monatsdaten am Monatsersten) ist das Jahresende der letzte Wert
#' im Dezember und das erste, unvollstaendige Jahr entfaellt; bei Jahresdaten (eine Zeile je Jahr) entfaellt das erste
#' Jahr. Fallen alle Zeilen auf den 1.1. (Jahresdaten zum Jahresanfang), gilt jeder Wert als Jahresende des Vorjahres:
#' die Rendite vom 1.1.2010 zum 1.1.2011 steht in der Zeile 2010 (bis 1.6.4 und bei anderen Daten das Jahr des Datums).
#'
#' @param x Eine Reihe: \code{SimLevResult} aus [simulation()] (verwendet
#'   wird der um Ein- und Auszahlungen bereinigte Wertindex aus
#'   [result_index()]) oder \code{data.frame} mit Spalte \code{date} und
#'   einer Wertspalte (\code{value}, sonst die erste numerische Spalte;
#'   Niveaus, keine Renditen; fehlende Werte werden fortgeschrieben). Eine
#'   Liste mehrerer Reihen wird nicht angenommen; dafuer die Funktion je
#'   Element aufrufen, z. B. \code{lapply(liste, result_heatmap)}. Bei
#'   \code{print()}/\code{plot()}: Objekt der Klasse \code{SimLevHeatmap}.
#' @param inflation Optional fuer reale Renditen: \code{NULL} (Standard) =
#'   nominal; eine Zahl = Inflationsrate in Prozent p. a. (2 = 2 %), tageweise
#'   aufgezinst mit \eqn{(1 + i/100)^{Tage/365.25}}; oder ein Preisindex als
#'   \code{data.frame(date, Wert)} (Niveaus, z. B. VPI; jeder Wert gilt ab
#'   seinem Datum) bzw. benannter numerischer Vektor mit Datumsnamen. Die
#'   Werte werden durch den Index relativ zum Startdatum geteilt.
#' @param max_years Laengste Haltedauer in Jahren (ganze Zahl, Standard 30);
#'   hoechstens die Zahl der verfuegbaren Jahre.
#'   Seit 1.6.4 eine ganze Zahl >= 1.
#'   Seit 1.6.4 hoechstens 100.
#' @return Objekt der Klasse \code{SimLevHeatmap}, eine Liste mit
#'   \code{matrix} (Zeilen = Startjahr, Spalten = Haltedauer 1, 2, ... Jahre;
#'   annualisierte Rendite als Anteil, \code{NA} wenn der Zeitraum ueber das
#'   Datenende hinausgeht), \code{summary} (data.frame je Haltedauer:
#'   \code{years}, \code{min}, \code{median}, \code{max} (Anteil p. a.),
#'   \code{share_negative} (Anteil negativer Zeitraeume), \code{n} (Anzahl
#'   Zeitraeume)) und \code{real} (logisch, \code{TRUE} mit
#'   \code{inflation}). \code{print()} zeigt die Zusammenfassung fuer 1, 3,
#'   5, 10, 15, 20, 25 und 30 Jahre in Prozent; \code{plot()} zeichnet die
#'   Heatmap (Farbskala bei +/- 25 % begrenzt).
#' @seealso [result_analysis()], [result_index()], [simulation()], [series_deflate()]
#' @examples
#' set.seed(1); n <- 12 * 365
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
#' d$value <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
#' hm <- result_heatmap(d, inflation = 2, max_years = 10)   # real, 2 Prozent p. a.
#' hm
#' round(100 * hm$matrix[1:3, 1:3], 1)                        # in Prozent p. a.
#' plot(hm)
#' @export
result_heatmap <- function(x, inflation = NULL, max_years = 30L) {
  chk_int1(max_years, "result_heatmap", "max_years")   # seit 1.6.4 (vorher z. B. 2.5 oder -2 je Sprache anders)
  chk_max(max_years, SL_MAX_JAHRE, "result_heatmap", "max_years")
  s <- .da_series(x, "x")
  if (!is.null(inflation)) s <- .da_deflate(s, inflation)
  # seit 1.7.0 im Kern (aus_heatmap_ends, aus_heatmap_matrix): Jahresenden und Matrix wie bis 1.6.6. Seit 1.6.5: fallen
  # alle Zeilen auf den 1.1. (Jahresdaten zum Jahresanfang), gilt jeder Wert als Jahresende des Vorjahres (Zeile und
  # Beschriftung); sonst zaehlt das Jahr des Datums. Rumpfjahr am Ende weglassen: vollstaendig, wenn das Datenende
  # um weniger als die groesste Zeilenluecke der Reihe (nur Zeilen mit echten Werten; hoechstens 7 Tage, z. B.
  # Feiertage bei Handelstagen) vor dem 31.12. liegt. Haltedauer nach Kalenderjahren (fehlendes Jahr = leere Zellen);
  # grobe Daten (mittlerer Zeilenabstand ueber 7 Tage, z. B. Monatsdaten am Monatsersten): Jahresende ist der
  # Dezemberwert, das erste Jahr entfaellt; Jahresdaten (eine Zeile je Jahr) wie bisher bis auf das erste Jahr
  m <- length(s$date)
  o <- .Call(C_aus_heatmap_ends, as.double(c(as.numeric(s$date), s$filled, s$value)), m, max_years, 2 * m + 6)
  if (o[1L] == 1) warning(simpleWarning("no non-missing arguments to max; returning -Inf", quote(max(gaps))))
  ny <- o[2L]
  if (ny < 1L) stop(chk_msg("b2b.m_result_heatmap"))
  H <- o[3L]; k <- o[4L]
  h <- .Call(C_aus_heatmap_matrix, as.double(c(o[4L + seq_len(k)], o[5L + m + seq_len(k)])), k, ny, H,
             ny * H + 5 * H + ny + 1)
  M <- matrix(h[seq_len(ny * H)], ny, H, dimnames = list(as.integer(h[ny * H + 5 * H + seq_len(ny)]), seq_len(H)))
  sv <- function(j) stats::setNames(h[ny * H + (j - 1) * H + seq_len(H)], colnames(M))
  for (i in seq_len(h[ny * H + 5 * H + ny + 1]))                # Spalten ohne Wert: Warnungen von min und max wie bisher
    warning(simpleWarning("no non-missing arguments to min; returning Inf", quote(FUN(newX[, i], ...))))
  for (i in seq_len(h[ny * H + 5 * H + ny + 1]))
    warning(simpleWarning("no non-missing arguments to max; returning -Inf", quote(FUN(newX[, i], ...))))
  summ <- data.frame(years = seq_len(H), min = sv(1), median = sv(2), max = sv(3), share_negative = sv(4), n = sv(5))
  structure(list(matrix = M, summary = summ, real = !is.null(inflation)), class = "SimLevHeatmap")
}

#' @rdname result_heatmap
#' @param ... Bei \code{print()} ungenutzt; bei \code{plot()} an
#'   [graphics::image()] weitergereicht.
#' @export
print.SimLevHeatmap <- function(x, ...) {
  cat(sprintf("Renditen je Startjahr und Haltedauer (%s, annualisiert)\n\n", if (x$real) "real" else "nominal"))
  s <- x$summary; k <- unique(c(1, 3, 5, 10, 15, 20, 25, 30)); s <- s[s$years %in% k, ]
  print(data.frame(Jahre = s$years, Minimum = sprintf("%.1f %%", 100 * s$min), Median = sprintf("%.1f %%", 100 * s$median),
                   Maximum = sprintf("%.1f %%", 100 * s$max), `negativ` = sprintf("%.0f %%", 100 * s$share_negative),
                   Zeitraeume = s$n, check.names = FALSE), row.names = FALSE)
  invisible(x)
}

#' @rdname result_heatmap
#' @export
plot.SimLevHeatmap <- function(x, ...) {
  M <- 100 * x$matrix
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  graphics::par(mar = c(4, 4.4, 2.6, 5.5), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.75)
  lim <- max(abs(M), na.rm = TRUE); lim <- min(lim, 25)
  pal <- grDevices::colorRampPalette(c("#B5562B", "#F2E9DC", "#2C6E9B"))(51)
  yrs <- as.integer(rownames(M))
  Mc <- M; Mc[Mc > lim] <- lim; Mc[Mc < -lim] <- -lim
  graphics::image(yrs, seq_len(ncol(M)), Mc, col = pal, zlim = c(-lim, lim),
                  xlab = "Startjahr", ylab = "Haltedauer (Jahre)",
                  main = sprintf("Annualisierte %s Rendite", if (x$real) "reale" else "nominale"), ...)
  graphics::box()
  graphics::par(xpd = TRUE)
  usr <- graphics::par("usr"); yy <- seq(usr[3], usr[4], length.out = 52)
  graphics::rect(usr[2] + 0.02 * diff(usr[1:2]), yy[-52], usr[2] + 0.05 * diff(usr[1:2]), yy[-1], col = pal, border = NA)
  graphics::text(usr[2] + 0.06 * diff(usr[1:2]), c(usr[3], mean(usr[3:4]), usr[4]), sprintf("%+.0f %%", c(-lim, 0, lim)), adj = 0, cex = 0.7)
  invisible(x)
}

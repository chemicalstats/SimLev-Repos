# dsh_plot_dashboard.R
# Umfassende Dashboard-Grafiken fuer SimLev-Ergebnisse

#' Layout fuer style = "custom": 1-2 Panels in einer Zeile, sonst 2 Spalten mit bis zu 4 Zeilen;
#' freie Felder 0 (leer), damit kein Panel doppelt erscheint (bei 3, 5, 7 Panels)
#' @keywords internal
#' @noRd
.dash_custom_layout <- function(n) {
  nr <- c(1L, 1L, 2L, 2L, 3L, 3L, 4L, 4L)[n]; nc <- ceiling(n / nr)
  matrix(c(seq_len(n), rep(0L, nr * nc - n)), nrow = nr, byrow = TRUE)
}

# Titel des Felds rollierende Renditen (seit 1.7.0): Zahl und Einheit aus dem Kern (dsh_rolling: ganze
# Jahre, ganze Monate, sonst Kalendertage)
.dash_roll_titel <- function(zahl, einheit)
  sprintf("Rollierende %.0f-%s-Renditen (annualisiert)", zahl, c("Tage", "Monats", "Jahres")[einheit + 1])

# compare ueber dieselben Tage (seit 1.7.0): erster Tag mit anderem Datum als Fehler mit beiden Daten
.pruef_compare_tage <- function(compare, x) {
  k <- which(as.numeric(compare$dates) != as.numeric(x$dates))
  if (length(k)) chk_stop("b9.compare_tage", k[1L], format(compare$dates[k[1L]]), format(x$dates[k[1L]]))
  invisible(NULL)
}

#' Dashboard-Grafik fuer Simulationsergebnisse erstellen
#'
#' Zeichnet ein mehrteiliges Dashboard (Basisgrafik) fuer ein SimLevResult.
#' Massgebliche Beschreibung: Hilfeseite \code{?plot.SimLevResult}.
#'
#' @param x Ein SimLevResult-Objekt
#' @param style Zeichenkette: "full" (alle Panels, Standard), "compact" (4 Kern-Panels) oder "custom"
#' @param panels Zeichenvektor: Welche Panels gezeichnet werden (nur bei style = "custom";
#'   sonst Warnung). Moeglich: "performance", "drawdown", "distribution", "rolling", "monthly",
#'   "stats", "correlation", "comparison" (eindeutige Abkuerzungen erlaubt, unbekannte
#'   Namen sind ein Fehler)
#' @param compare Optional: zweites SimLevResult-Objekt zum Vergleich (gleicher Zeitraum)
#' @param colors Benannte Liste: eigenes Farbschema (primary, secondary, positive, negative,
#'   neutral, background, grid; R-Farbname oder Hex-Code, ungueltige Farben sind ein Fehler; Farbnummern als
#'   Text seit 1.6.4 nur aus ASCII-Ziffern, z. B. "3", nicht "3.0" oder "0x1");
#'   nicht genannte Elemente aus dem Standard, unbekannte Namen sind ein Fehler;
#'   NULL = Standard-Farbschema
#' @param rolling_window Fenster der rollierenden Renditen in Jahren (Zahl > 0, Standard 1; seit 1.7.0, bis 1.6.6
#'   fest 30 Zeilen)
#' @param ... nicht verwendet; seit 1.6.4 sind benannte Argumente, die plot.SimLevResult nicht kennt, ein Fehler
#'
#' @return NULL, unsichtbar (die Grafik entsteht als Nebeneffekt)
#' @export
#'
#' @examples
#' result <- simulation(data, strategy, start_value = 10000)
#' 
#' # Vollstaendiges Dashboard
#' plot(result)
#' 
#' # Kompakte Variante
#' plot(result, style = "compact")
#' 
#' # Eigene Panel-Auswahl
#' plot(result, style = "custom", panels = c("performance", "drawdown", "distribution"))
#' 
#' # Zwei Strategien vergleichen
#' result2 <- simulation(data, strategy2, start_value = 10000)
#' plot(result, compare = result2)
#' @noRd
plot.SimLevResult <- function(
    x, 
    style = c("full", "compact", "custom"),
    panels = c("performance", "drawdown", "distribution", "rolling", "monthly", "stats"),
    compare = NULL,
    colors = NULL,
    rolling_window = 1,
    ...
) {
  # seit 1.6.4: benannte unbekannte Argumente sind ein Fehler (bis 1.6.3 still ignoriert)
  chk_dots(names(match.call(expand.dots = FALSE)$...) %||% character(0), character(0), "plot.SimLevResult")
  chk_num1(rolling_window, "plot.SimLevResult", "rolling_window", lo = 0, lo_open = TRUE)   # seit 1.7.0
  # seit 1.6.5: unbekannter style als Paketmeldung (Abkuerzungen wie bei match.arg bleiben erlaubt)
  style <- tryCatch(match.arg(style), error = function(e)
    chk_stop("auswahl", "plot.SimLevResult", "style", paste0("\"", c("full", "compact", "custom"), "\"", collapse = ", ")))
  panels_given <- !missing(panels)
  
  # panels pruefen: Tippfehler sind ein Fehler (match.arg(several.ok = TRUE) verwirft
  # nicht passende Werte still); Abkuerzungen wie bei match.arg erlaubt
  all_panels <- c("performance", "drawdown", "distribution", "rolling", "monthly", "stats", "correlation", "comparison")
  if (!is.character(panels) || !length(panels) || anyNA(panels))
    stop(chk_msg("c.m_plot_simlevresult", # seit 1.6.4 ohne Wert
                 paste0("\"", all_panels, "\"", collapse = ", ")))
  pm <- pmatch(panels, all_panels, duplicates.ok = TRUE)
  if (anyNA(pm))
    stop(chk_msg("c.m_plot_simlevresult_2", paste0("\"", panels[is.na(pm)], "\"", collapse = ", "), paste0("\"", all_panels, "\"", collapse = ", ")))
  panels <- unique(all_panels[pm])
  if (panels_given && style != "custom")
    warning(chk_msg("c.m_plot_simlevresult_3", style))
  
  # Standard-Farbschema; eigene Farben ergaenzen es (Teilangabe moeglich)
  default_colors <- list(
    primary = "#2E86AB",      # Blau
    secondary = "#A23B72",    # Violett
    positive = "#06A77D",     # Gruen
    negative = "#D62246",     # Rot
    neutral = "#6C757D",      # Grau
    background = "#F8F9FA",   # Hellgrau
    grid = "#E9ECEF"          # Gitterlinien
  )
  if (is.null(colors)) colors <- default_colors else {
    if (!(is.list(colors) || is.character(colors)) || is.null(names(colors)) || any(names(colors) == ""))
      stop(chk_msg("c.m_plot_simlevresult_4", paste(names(default_colors), collapse = ", ")))
    unk <- setdiff(names(colors), names(default_colors))
    if (length(unk)) stop(chk_msg("c.m_plot_simlevresult_5", paste0("'", unk, "'", collapse = ", "), paste(names(default_colors), collapse = ", ")))
    # Farbwerte pruefen: je Element ein Wert, den grDevices::col2rgb() versteht (Name oder Hex-Code)
    # seit 1.6.4 gelten nur reine ASCII-Ganzzahltexte als Farbnummer ("3.0", "2e0", "0x1" Fehler)
    ok <- vapply(as.list(colors), function(v) length(v) == 1 && !is.na(v) && (is.character(v) || is.numeric(v)) &&
                   !(is.character(v) && grepl("^[0-9]", v) && !grepl("^[0-9]+$", v)) &&
                   !inherits(tryCatch(grDevices::col2rgb(v), error = function(e) e), "error"), TRUE)
    if (!all(ok)) stop(chk_msg("c.m_plot_simlevresult_6", paste0("'", names(colors)[!ok], "'", collapse = ", ")))   # seit 1.6.4 nur die Namen
    colors <- utils::modifyList(default_colors, as.list(colors))
  }
  # Transparenz ueber adjustcolor() (gleiche RGBA-Werte wie das fruehere Hex-Suffix "30"/"40"/"80" bei
  # Standardfarben; funktioniert auch mit Farbnamen)
  alpha_col <- function(col, a) grDevices::adjustcolor(col, alpha.f = a / 255)
  
  # compare: Ergebnis ueber dieselben Tage (wird auf der Datumsachse von x gezeichnet)
  if (!is.null(compare) && (!inherits(compare, "SimLevResult") || length(compare$worth) != length(x$worth)))
    stop(if (!inherits(compare, "SimLevResult"))   # seit 1.6.4 ohne Klasse der Eingabe
           chk_msg("c.m_plot_dashboard")
         else chk_msg("m.plot_dashboard", length(compare$worth), length(x$worth)))
  if (!is.null(compare)) .pruef_compare_tage(compare, x)   # seit 1.7.0: auch dieselben Daten (bis 1.6.6 nur die Zahl)
  # style = "custom": Panels, die einen Vergleich brauchen, ohne compare nicht zeichnen (mit Warnung statt Leerfeld)
  if (style == "custom" && is.null(compare) && any(need <- panels %in% c("correlation", "comparison"))) {
    skipped <- panels[need]
    warning(chk_msg("c.m_alpha_col", paste0("\"", skipped, "\"", collapse = ", "), if (length(skipped) > 1) "ben\u00f6tigen" else "ben\u00f6tigt"))
    panels <- panels[!need]
  }
  
  # Layout je nach Stil festlegen
  if (style == "full") {
    if (!is.null(compare)) {
      layout_matrix <- matrix(c(
        1, 1, 2, 2,
        3, 3, 4, 4,
        5, 5, 6, 6,
        7, 7, 8, 8
      ), nrow = 4, byrow = TRUE)
      selected_panels <- c("performance", "drawdown", "distribution", "rolling", 
                          "monthly", "correlation", "stats", "comparison")
    } else {
      layout_matrix <- matrix(c(
        1, 1, 2, 2,
        3, 3, 4, 4,
        5, 5, 6, 6
      ), nrow = 3, byrow = TRUE)
      selected_panels <- c("performance", "drawdown", "distribution", 
                          "rolling", "monthly", "stats")
    }
  } else if (style == "compact") {
    layout_matrix <- matrix(c(1, 2, 3, 4), nrow = 2, byrow = TRUE)
    selected_panels <- c("performance", "drawdown", "distribution", "stats")
  } else {
    # Custom - vom Nutzer gewaehlte Panels
    layout_matrix <- if (length(panels)) .dash_custom_layout(length(panels)) else matrix(1L)   # nichts zeichenbar: Hinweisfeld
    selected_panels <- panels
  }
  
  # Layout einrichten
  old_par <- par(no.readonly = TRUE)
  on.exit(par(old_par))
  
  layout(layout_matrix)
  par(mar = c(4, 4, 3, 2), bg = colors$background)
  
  # Kurzform fuer Achsen und Endwert (Einheit EUR im Achsentitel): Tsd. bzw. Mio.; Achsenwerte mit so
  # vielen Nachkommastellen, dass sie exakt sind (12.5 Tsd. statt 12 Tsd.), Endwert mit 3 gueltigen Stellen
  # seit 1.6.5: erreicht der gerundete Betrag 1000, die naechste Einheit; beim Endwert nach dem Runden
  # hoechstens 3 gueltige Stellen (bis 1.6.4 "1000 Tsd." bzw. "100.0")
  # seit 1.7.0 rechnet der Kern Einheit und Stellen (dsh_amount); ein fehlender Betrag (bei Achsenwerten
  # auch ein unendlicher) bricht wie bisher ab
  format_amount <- function(x, signif3 = FALSE) {
    z <- as.numeric(x); n <- length(z)
    o <- .Call(C_dsh_amount, as.numeric(z), signif3, 4 * n)
    st <- o[3 * n + seq_len(n)]; u <- o[2 * n + seq_len(n)]
    # seit 1.7.0: fehlender Betrag als "NA", unendlicher als "Inf Mio." (bis 1.6.6 Abbruch, in den Sprachen verschieden)
    ifelse(st == 1, "NA", paste0(sprintf("%.*f", as.integer(o[n + seq_len(n)]), o[seq_len(n)]),
                                 ifelse(u == 2, " Mio.", ifelse(u == 1, " Tsd.", ""))))
  }
  
  # Beschriftung mit hinterlegtem Hintergrund (bleibt lesbar, wenn eine Kurve darunter verlaeuft)
  label_bg <- function(x, y, lab, adj, col, cex = 1, font = 2, xpd = FALSE) {
    x <- as.numeric(x); w <- strwidth(lab, cex = cex, font = font); h <- strheight(lab, cex = cex, font = font)
    x0 <- x - adj[1] * w; y0 <- y - adj[2] * h; px <- 0.3 * strwidth("m", cex = cex)
    rect(x0 - px, y0 - 0.2 * h, x0 + w + px, y0 + 1.2 * h, col = alpha_col(colors$background, 0xD9), border = NA, xpd = xpd)
    text(x, y, lab, adj = adj, col = col, cex = cex, font = font, xpd = xpd)
  }
  
  # Daten entnehmen
  dates <- if (!is.null(x$dates)) x$dates else seq_along(x$worth)
  n_days <- length(x$worth)

  # Kennzahlen wie in x$statistics (simulation()): Tagesrenditen um
  # Einzahlungen bereinigt, aufgefuellte Tage (LOCF) ausgeschlossen, Annualisierung
  # mit der tatsaechlichen Beobachtungsfrequenz statt fest 252
  .dash <- .dashboard_returns(x)
  # Mit Sparplan: CAGR geldgewichtet (XIRR), Drawdowns und Gesamtrendite zeitgewichtet (twr_index)
  ext <- .dash$external_flows
  # Kennzahlen seit 1.7.0 im Kern (dsh_total_return, dsh_ann_vol, dsh_max_r, dsh_start_capital)
  tot_ret <- function(r) { f <- .dashboard_returns(r)
    .Call(C_dsh_total_return, f$external_flows, tail(f$twr_index, 1), head(r$worth, 1), tail(r$worth, 1), 1) }
  ann_vol <- function(r) .Call(C_dsh_ann_vol, r$statistics$sd, .dashboard_returns(r)$ppy, 1)
  max_r <- function(v) { o <- .Call(C_dsh_max_r, as.numeric(v), 2)
    if (o[2] == 1) warning(gettext("no non-missing arguments to max; returning -Inf", domain = "R"), call. = FALSE)
    o[1] }
  empty_panel <- function(title) {
    plot.new(); plot.window(xlim = c(0, 1), ylim = c(0, 1))
    title(title, col.main = colors$primary, cex.main = 1.3, font.main = 2)
    text(0.5, 0.5, "Zu wenige Daten", cex = 1.1, col = colors$neutral)
  }
  if (!length(selected_panels)) {                    # style = "custom" ohne zeichenbare Panels
    plot.new(); plot.window(xlim = c(0, 1), ylim = c(0, 1))
    text(0.5, 0.5, sprintf("Keine zeichenbaren Panels:\n%s ohne Vergleichsergebnis (compare)", paste(skipped, collapse = ", ")),
         cex = 1.1, col = colors$neutral)
  }
  
  # ===========================================================================
  # PANEL 1: PORTFOLIO-ENTWICKLUNG
  # ===========================================================================
  if ("performance" %in% selected_panels) {
    # y-Bereich ueber alle gezeichneten Kurven (Depotwert, Vergleich, Einzahlungen), damit nichts
    # abgeschnitten wird; nur Depotwert: wie bisher range(x$worth)
    y_rng <- range(c(x$worth, if (!is.null(compare)) compare$worth, if (ext) .dash$invested), finite = TRUE)
    # Raender nach der Breite der Achsenbeschriftung (Einheit im Achsentitel) und des Endwert-Labels,
    # damit nichts abgeschnitten wird oder ueberlappt
    y_ticks <- pretty(y_rng); tick_lab <- format_amount(y_ticks)
    final_val <- tail(x$worth, 1); final_lab <- format_amount(final_val, signif3 = TRUE)
    csi <- par("csi")
    w_tick <- max(strwidth(tick_lab, units = "inches", cex = par("cex.axis"))) / csi
    w_end <- strwidth(final_lab, units = "inches", cex = 0.9, font = 2) / csi
    par(mar = c(4, w_tick + 2.6, 3, max(2, w_end + 1)))
    plot(dates, x$worth, 
         type = "n",
         ylim = y_rng,
         xlab = "", 
         ylab = "",
         main = "Wertentwicklung des Depots",
         col.main = colors$primary,
         cex.main = 1.3,
         font.main = 2,
         las = 1,
         yaxt = "n")
    
    # Gitter zeichnen
    grid(col = colors$grid, lty = 1, lwd = 0.5)
    
    # Flaeche unter der Kurve schattieren
    polygon(c(dates, rev(dates)), 
            c(x$worth, rep(min(x$worth), length(dates))),
            col = alpha_col(colors$primary, 0x30),
            border = NA)
    
    # Linie zeichnen
    lines(dates, x$worth, col = colors$primary, lwd = 2.5)
    # Mit Sparplan: Summe der Einzahlungen (Startwert + Sparraten) als Treppenlinie
    if (ext) lines(dates, .dash$invested, col = colors$neutral, lwd = 1.5, lty = 3, type = "s")
    
    # Vergleichsergebnis einzeichnen, falls angegeben
    if (!is.null(compare)) {
      lines(dates, compare$worth, col = colors$secondary, lwd = 2.5, lty = 2)
      legend("topleft", 
             legend = c("Strategie 1", "Strategie 2", if (ext) "Einzahlungen"),
             col = c(colors$primary, colors$secondary, if (ext) colors$neutral),
             lty = c(1, 2, if (ext) 3),
             lwd = 2,
             bg = "white",
             box.col = colors$grid)
    } else if (ext) {
      legend("topleft", legend = c("Depotwert", "Einzahlungen"), col = c(colors$primary, colors$neutral),
             lty = c(1, 3), lwd = 2, bg = "white", box.col = colors$grid)
    }
    
    # Eigene y-Achse (Betraege ohne Einheit, Einheit im Achsentitel)
    axis(2, at = y_ticks, labels = tick_lab, las = 1)
    title(ylab = "Depotwert (EUR)", line = w_tick + 1.4)
    
    # Endwert beschriften (im rechten Rand, nicht abgeschnitten)
    label_bg(as.numeric(tail(dates, 1)) + strwidth("m", cex = 0.9), final_val, final_lab, adj = c(0, 0.5),
             col = colors$primary, cex = 0.9, xpd = NA)
    par(mar = c(4, 4, 3, 2))
  }
  
  # ===========================================================================
  # PANEL 2: DRAWDOWN-GRAFIK
  # ===========================================================================
  if ("drawdown" %in% selected_panels) {
    drawdowns_pct <- x$drawdowns * 100
    
    plot(dates, -drawdowns_pct,
         type = "n",
         xlab = "",
         ylab = "Drawdown (%)",
         main = if (ext) "Drawdown-Analyse (zeitgewichtet)" else "Drawdown-Analyse",
         col.main = colors$primary,
         cex.main = 1.3,
         font.main = 2,
         las = 1,
         ylim = c(min(-drawdowns_pct) * 1.1, 0))
    
    # Gitter zeichnen
    grid(col = colors$grid, lty = 1, lwd = 0.5)
    
    # Flaeche schattieren
    polygon(c(dates, rev(dates)),
            c(-drawdowns_pct, rep(0, length(dates))),
            col = alpha_col(colors$negative, 0x40),
            border = NA)
    
    # Linie zeichnen
    lines(dates, -drawdowns_pct, col = colors$negative, lwd = 2)
    
    # Linie fuer den maximalen Drawdown
    max_dd <- max_r(drawdowns_pct)
    abline(h = -max_dd, col = colors$negative, lty = 2, lwd = 1.5)
    label_bg(dates[1], -max_dd, sprintf("Max.: %.1f%%", max_dd), adj = c(0, -0.5), col = colors$negative)
  }
  
  # ===========================================================================
  # PANEL 3: RENDITEVERTEILUNG
  # ===========================================================================
  if ("distribution" %in% selected_panels && length(.dash$returns) < 3) {
    empty_panel("Verteilung der Tagesrenditen")
  } else if ("distribution" %in% selected_panels) {
    # Taegliche Renditen in Prozent (einzahlungsbereinigt, ohne aufgefuellte Tage); seit 1.7.0 rechnet der Kern
    # (dsh_daily_pct, dsh_distribution) Prozent, Mittel, Standardabweichung und die Normalverteilung
    nr <- length(.dash$returns)
    returns <- .Call(C_dsh_daily_pct, as.numeric(.dash$returns), nr, nr + 2)[seq_len(nr)]
    
    h <- hist(returns,
         breaks = 50,
         col = alpha_col(colors$primary, 0x80),
         border = colors$primary,
         main = "Verteilung der Tagesrenditen",
         xlab = "Tagesrendite (%)",
         ylab = "H\u00e4ufigkeit",
         col.main = colors$primary,
         cex.main = 1.3,
         font.main = 2,
         las = 1)
    
    # Normalverteilung ueberlagern: 100 Stuetzstellen von min bis max, seit 1.6.4 mit der Klassenbreite der Balken
    # (bis 1.6.3 diff(range) / 50)
    nb <- length(h$breaks)
    dv <- .Call(C_dsh_distribution, as.numeric(c(returns, h$breaks)), nr, nb, 2 * nb + 203)
    lines(dv[2 * nb + 3 + seq_len(100)], dv[2 * nb + 103 + seq_len(100)], col = colors$secondary, lwd = 2, lty = 2)
    
    # Senkrechte Linie beim Mittelwert
    abline(v = dv[1], col = colors$positive, lwd = 2, lty = 2)
    
    # Kennzahlen einblenden
    legend("topright",
           legend = c(
             sprintf("Mittel: %.2f%%", dv[1]),
             sprintf("Std.-Abw.: %.2f%%", dv[2]),
             sprintf("Schiefe: %.2f", x$statistics$skewness),
             sprintf("W\u00f6lbung: %.2f", x$statistics$kurtosis)
           ),
           bty = "o", box.col = NA, bg = alpha_col(colors$background, 0xD9),   # lesbar auch ueber Balken
           text.col = colors$primary,
           cex = 0.9)
  }
  
  # ===========================================================================
  # PANEL 4: ROLLIERENDE RENDITEN
  # ===========================================================================
  if ("rolling" %in% selected_panels) {
    # Rollierende Renditen (einzahlungsbereinigt) ueber rolling_window Jahre (seit 1.7.0; bis 1.6.6 fest bis zu 30
    # Zeilen), kalendergenau annualisiert: Exponent 365.25 / Kalendertage des Fensters (im Kern, dsh_rolling:
    # Fenster in Kalendertagen, erste Zeile, Zahl der Werte, Werte)
    ro <- .Call(C_dsh_rolling, as.numeric(c(.dash$all_returns, as.numeric(dates))), n_days, rolling_window,
                n_days + 5)
    i0 <- ro[2]; cnt <- ro[3]
    if (cnt > 0) {
      rolling_returns <- ro[5 + seq_len(cnt)]
      
      rolling_dates <- dates[i0 - 1 + seq_len(cnt)]
      
      plot(rolling_dates, rolling_returns,
           type = "n",
           xlab = "",
           ylab = "Rendite p. a. (%)",
           main = .dash_roll_titel(ro[4], ro[5]),
           col.main = colors$primary,
           cex.main = 1.3,
           font.main = 2,
           las = 1)
      
      # Gitter zeichnen
      grid(col = colors$grid, lty = 1, lwd = 0.5)
      
      # Nulllinie zeichnen
      abline(h = 0, col = colors$neutral, lty = 2)
      
      # Positive/negative Werte farblich unterscheiden; seit 1.7.0 je Vorzeichen eine Linie mit Luecken (NaN) statt
      # der Auswahl (bis 1.6.6 liefen gerade Sehnen ueber die Abschnitte des anderen Vorzeichens), am
      # Vorzeichenwechsel bis zur Nulllinie (dsh_sign_lines)
      n_platz <- 2 * cnt - 1
      lz <- .Call(C_dsh_sign_lines, as.numeric(c(as.numeric(rolling_dates), rolling_returns)), cnt, 1 + 3 * n_platz)
      k <- lz[1]
      lx <- lz[1 + seq_len(k)]
      lines(lx, lz[1 + n_platz + seq_len(k)], col = colors$positive, lwd = 1.5)       # ohne Wert zeichnet lines() nichts
      lines(lx, lz[1 + 2 * n_platz + seq_len(k)], col = colors$negative, lwd = 1.5)
      
      # CAGR-Linie zeichnen (mit Sparplan TTWROR, passend zu den zeitgewichteten Renditen)
      cagr_pct <- (if (ext) x$ttwror else x$cagr) * 100
      abline(h = cagr_pct, col = colors$primary, lty = 2, lwd = 1.5)
      label_bg(dates[1], cagr_pct, sprintf(if (ext) "TTWROR: %.1f%%" else "CAGR: %.1f%%", cagr_pct),
               adj = c(0, -0.5), col = colors$primary, cex = 0.9)
    } else {
      empty_panel("Rollierende Renditen (annualisiert)")
    }
  }
  
  # ===========================================================================
  # PANEL 5: HEATMAP DER MONATSRENDITEN
  # ===========================================================================
  if ("monthly" %in% selected_panels) {                          # dates ist nie NULL (oben)
    # Monatsrenditen: Monatsende zu Monatsende (erster Monat ab Starttag), einzahlungsbereinigt, verkettete
    # Tagesrenditen des Monats; Matrix Jahre x Monate (seit 1.7.0 im Kern, dsh_monthly)
    dates_date <- as.Date(dates)
    yy <- as.integer(format(dates_date, "%Y")); mm <- as.integer(format(dates_date, "%m")); ny <- length(unique(yy))
    mo <- .Call(C_dsh_monthly, as.numeric(c(0, .dash$all_returns, yy, mm)), n_days, ny, 13 * ny)
    monthly_matrix <- matrix(mo[ny + seq_len(12 * ny)], nrow = ny, ncol = 12, byrow = TRUE,
                             dimnames = list(as.character(mo[seq_len(ny)]), month.abb))
    
    # Heatmap zeichnen
    w_year <- max(strwidth(rownames(monthly_matrix), units = "inches", cex = par("cex.axis"))) / par("csi")
    par(mar = c(5, max(4, w_year + 2.6), 3, 3))
    
    # Farbpalette festlegen
    breaks <- seq(-10, 10, length.out = 21)
    cols <- colorRampPalette(c(colors$negative, "white", colors$positive))(20)
    
    image(1:12, 1:nrow(monthly_matrix), t(pmin(pmax(monthly_matrix, -10), 10)),
          col = cols,
          breaks = breaks,
          xlab = "Monat",
          ylab = "",
          main = "Monatsrenditen (%)",
          col.main = colors$primary,
          cex.main = 1.3,
          font.main = 2,
          axes = FALSE)
    
    axis(1, at = 1:12, labels = .monate_kurz, las = 2)
    axis(2, at = 1:nrow(monthly_matrix), labels = rownames(monthly_matrix), las = 1)
    title(ylab = "Jahr", line = w_year + 1.4)
    
    # Werte als Text eintragen
    for (i in 1:nrow(monthly_matrix)) {
      for (j in 1:12) {
        if (!is.na(monthly_matrix[i, j])) {
          text(j, i, sprintf("%.1f", monthly_matrix[i, j]),
               col = if(abs(monthly_matrix[i, j]) > 5) "white" else "black",
               cex = 0.7)
        }
      }
    }
    
    par(mar = c(4, 4, 3, 2))
  }
  
  # ===========================================================================
  # PANEL 6: TABELLE DER KENNZAHLEN
  # ===========================================================================
  if ("stats" %in% selected_panels) {
    plot.new()
    plot.window(xlim = c(0, 1), ylim = c(0, 1))
    
    title("Kennzahlen", 
          col.main = colors$primary,
          cex.main = 1.3,
          font.main = 2)
    
    # Kennzahlen aufbereiten
    stats <- list(
      "Rendite" = c(
        sprintf(if (ext) "CAGR (geldgew.): %+.2f%%" else "CAGR: %+.2f%%", x$cagr * 100),
        sprintf("TTWROR: %+.2f%%", x$ttwror * 100),
        sprintf(if (ext) "Gesamtrendite (TWR): %+.2f%%" else "Gesamtrendite: %+.2f%%", tot_ret(x) * 100)
      ),
      "Risiko" = c(
        sprintf(if (ext) "Max. Drawdown (TWR): %.2f%%" else "Max. Drawdown: %.2f%%", max_r(x$drawdowns) * 100),
        sprintf("Volatilit\u00e4t je Tag: %.2f%%", x$statistics$sd * 100),
        sprintf("Volatilit\u00e4t p. a.: %.2f%%", ann_vol(x) * 100)
      ),
      "Renditeprofil" = c(
        sprintf("Sharpe Ratio: %.2f", x$statistics$sharpe),
        sprintf("Schiefe: %.2f", x$statistics$skewness),
        sprintf("W\u00f6lbung: %.2f", x$statistics$kurtosis)
      ),
      "Depot" = c(
        # Startkapital brutto (vor Kaufkosten) = invested[1] ohne die Einzahlung des Starttags (Sparrate am
        # ersten Tag, Summe report$<asset>$flows[1]), also start_value; aeltere Ergebnisse ohne invested:
        # Depotwert am Starttag (volle Betraege wie in print())
        if (length(x$invested) == n_days) sprintf("Startkapital: %.2f EUR", .Call(C_dsh_start_capital,
          as.numeric(vapply(x$report, function(a) if (length(a$flows) == n_days) as.numeric(a$flows[1]) else 0, 0)),
          x$invested[1], 1))
        else sprintf("Depotwert Starttag: %.2f EUR", head(x$worth, 1)),
        sprintf("Endwert: %.2f EUR", tail(x$worth, 1)),
        if (ext) sprintf("Eingezahlt: %.2f EUR", tail(.dash$invested, 1)),
        sprintf("Dauer: %d Tage", n_days)
      )
    )
    
    if (!is.null(compare)) {
      stats[["Vergleich"]] <- c(
        sprintf("Diff. CAGR: %+.2f%%", (x$cagr - compare$cagr) * 100),
        sprintf("Diff. Gesamtrendite: %+.2f%%", (tot_ret(x) - tot_ret(compare)) * 100),
        sprintf("Diff. Volatilit\u00e4t: %+.2f%%", (ann_vol(x) - ann_vol(compare)) * 100)
      )
    }
    
    # Abschnitte untereinander, bei wenig Platz in zwei Spalten; die Schrift wird nur so weit
    # verkleinert, dass sich nichts ueberlappt und alles im Rahmen bleibt (Masse aus strheight/strwidth)
    lh <- strheight("Mg", cex = 1) * 1.45                         # Zeilenhoehe bei cex 1 (Nutzerkoordinaten)
    sec_h <- vapply(stats, function(v) 1 + 0.85 * length(v), 0)   # Abschnittshoehe in Zeilen
    sec_w <- vapply(seq_along(stats), function(i) max(strwidth(names(stats)[i], cex = 1, font = 2),
                                                      0.03 + strwidth(stats[[i]], cex = 0.85)), 0)
    col_fit <- function(grp, nc) {
      h <- vapply(seq_len(nc), function(k) { i <- which(grp == k); (sum(sec_h[i]) + 0.5 * (length(i) - 1)) * lh }, 0)
      w <- vapply(seq_len(nc), function(k) max(sec_w[grp == k]), 0)
      min(1, 0.88 / max(h), (0.92 / nc - 0.03) / max(w))
    }
    n_sec <- length(stats)
    best <- list(grp = rep(1L, n_sec), nc = 1L, sc = col_fit(rep(1L, n_sec), 1L))
    if (best$sc < 1 && n_sec > 1) for (k in seq_len(n_sec - 1)) {
      g <- rep(1:2, c(k, n_sec - k)); sc <- col_fit(g, 2L)
      if (sc > best$sc) best <- list(grp = g, nc = 2L, sc = sc)
    }
    sc <- best$sc
    for (k in seq_len(best$nc)) {
      x0 <- 0.05 + (k - 1) * 0.46; y <- 0.95
      for (i in which(best$grp == k)) {
        # Abschnittsueberschrift
        text(x0, y - 0.5 * lh * sc, names(stats)[i], font = 2, cex = sc, col = colors$primary, adj = c(0, 0.5))
        y <- y - lh * sc
        # Kennzahlen des Abschnitts
        for (v in stats[[i]]) {
          text(x0 + 0.03, y - 0.425 * lh * sc, v, font = 1, cex = 0.85 * sc, col = colors$neutral, adj = c(0, 0.5))
          y <- y - 0.85 * lh * sc
        }
        y <- y - 0.5 * lh * sc
      }
    }
    
    # Rahmen zeichnen
    rect(0.02, 0.02, 0.98, 0.98, border = colors$grid, lwd = 2)
  }
  
  # ===========================================================================
  # PANEL 7: ROLLIERENDE KORRELATION STRATEGIE / VERGLEICH (nur mit compare)
  # ===========================================================================
  if ("correlation" %in% selected_panels && !is.null(compare)) {
    # Bereinigte Tagesrenditen beider Ergebnisse (wie .dashboard_returns), aufgefuellte Tage (LOCF) in
    # einem der beiden ausgeschlossen; Fenster 252 Beobachtungen, bei kurzer Historie ein Viertel davon
    rc_x <- .dash$all_returns; rc_c <- .dashboard_returns(compare)$all_returns
    fill_of <- function(r) if (length(r$filled) == n_days) as.logical(r$filled)[-1] else logical(max(0, n_days - 1))
    ok <- !(fill_of(x) | fill_of(compare))
    # seit 1.7.0 im Kern (dsh_rolling_cor): Fenster, Korrelationen und Gesamtkorrelation
    rx <- rc_x[ok]; ry <- rc_c[ok]; m <- length(rx)
    co <- .Call(C_dsh_rolling_cor, as.numeric(c(rx, ry)), m, m + 3)
    k <- co[1]
    if (co[2] == 1) {
      rho <- co[3 + seq_len(m - k + 1)]
      rho_dates <- dates[-1][ok][k:m]
      rho_all <- co[3]
      plot(rho_dates, rho, type = "n", xlim = range(dates), ylim = c(-1, 1), xlab = "", ylab = "Korrelation",
           main = sprintf("Rollierende Korrelation (%d Tage)", k),
           col.main = colors$primary, cex.main = 1.3, font.main = 2, las = 1)
      grid(col = colors$grid, lty = 1, lwd = 0.5)
      abline(h = 0, col = colors$neutral, lty = 2)
      lines(rho_dates, rho, col = colors$primary, lwd = 1.5)
      if (is.finite(rho_all)) {
        abline(h = rho_all, col = colors$secondary, lty = 2, lwd = 1.5)
        label_bg(dates[1], rho_all, sprintf("Gesamt: %.2f", rho_all), adj = c(0, if (rho_all > 0.8) 1.5 else -0.5),
                 col = colors$secondary, cex = 0.9)
      }
    } else {
      empty_panel("Rollierende Korrelation")
    }
  }
  
  # ===========================================================================
  # PANEL 8: VERGLEICHSKENNZAHLEN (wenn compare angegeben)
  # ===========================================================================
  if ("comparison" %in% selected_panels && !is.null(compare)) {
    plot.new()
    plot.window(xlim = c(0, 1), ylim = c(0, 1))
    
    title("Strategievergleich",
          col.main = colors$primary,
          cex.main = 1.3,
          font.main = 2)
    
    # Vergleichstabelle
    # Mit Sparplan (in einem der Ergebnisse) ist CAGR geldgewichtet und Max DD zeitgewichtet
    ext_any <- ext || .dashboard_returns(compare)$external_flows
    metrics <- c(if (ext_any) "CAGR (MWR)" else "CAGR", if (ext_any) "Max. DD (TWR)" else "Max. DD", "Volatilit\u00e4t", "Sharpe")
    # Werte (Prozent ausser Sharpe), Differenz und Wertung seit 1.7.0 im Kern (dsh_compare): Max. DD und
    # Volatilitaet kleiner ist besser; Wertung 0 neutral (Differenz 0 auf zwei Stellen oder nicht endlich), 1 besser
    # seit 1.7.0: fehlt compare$cagr, steht NA in der Zeile CAGR (bis 1.6.6 rutschten die Werte eine Zeile nach oben)
    cv <- .Call(C_dsh_compare, as.numeric(c(x$cagr, max_r(x$drawdowns), ann_vol(x), x$statistics$sharpe,
                                           compare$cagr %||% NA_real_, max_r(compare$drawdowns), ann_vol(compare),
                                           compare$statistics$sharpe)), 16)
    strat1_vals <- cv[1:4]
    strat2_vals <- cv[5:8]
    
    # Zeilen und Kopfzeile innerhalb des Rahmens; Schrift bei wenig Platz verkleinert
    # (Zeilenhoehe und Spaltenbreite aus strheight/strwidth), damit sich nichts ueberlappt
    y_positions <- seq(0.70, 0.16, length.out = length(metrics))
    v1 <- sprintf("%.2f", strat1_vals); v2 <- sprintf("%.2f", strat2_vals)
    lh <- strheight("Mg", cex = 1, font = 2) * 1.3
    w_left <- max(strwidth(metrics, cex = 1, font = 2)) + max(strwidth(c(v1, "Strategie 1"), cex = 1, font = 2))
    sc <- min(1, 0.16 / lh, 0.27 / w_left, 0.27 / max(strwidth(c(v2, "Strategie 2"), cex = 1, font = 2)))
    
    for (i in seq_along(metrics)) {
      # Name der Kennzahl
      text(0.05, y_positions[i], metrics[i],
           font = 2, cex = sc, adj = 0)
      
      # Wert Strategie 1
      text(0.35, y_positions[i], v1[i],
           col = colors$primary, cex = 0.9 * sc, adj = 1)
      
      # Wert Strategie 2
      text(0.65, y_positions[i], v2[i],
           col = colors$secondary, cex = 0.9 * sc, adj = 1)
      
      # Differenz; Gruen = Strategie 1 besser (bei "kleiner ist besser" also negative Differenz), 0/NA neutral
      diff_col <- if (cv[12 + i] == 0) colors$neutral else if (cv[12 + i] == 1) colors$positive else colors$negative
      text(0.95, y_positions[i], sprintf("%+.2f", cv[8 + i]),
           col = diff_col, font = 2, cex = 0.9 * sc, adj = 1)
    }
    
    # Spaltenueberschriften
    text(0.35, 0.88, "Strategie 1", col = colors$primary, font = 2, cex = sc, adj = 1)
    text(0.65, 0.88, "Strategie 2", col = colors$secondary, font = 2, cex = sc, adj = 1)
    text(0.95, 0.88, "Differenz", col = colors$neutral, font = 2, cex = sc, adj = 1)
    
    # Rahmen
    rect(0.02, 0.02, 0.98, 0.98, border = colors$grid, lwd = 2)
  }
  
  invisible(NULL)
}


# Tagesrenditen fuer das Dashboard wie in simulation(): einzahlungsbereinigt
# (TTWROR-Tagesrenditen), aufgefuellte Tage (x$filled) ausgeschlossen, und
# Beobachtungen je Jahr fuer die Annualisierung; dazu Sparplan-Kennung,
# Einzahlungssumme und zeitgewichteter Index (aeltere Ergebnisse: aus report$flows)
.dashboard_returns <- function(x) {
  w <- as.numeric(x$worth); n <- length(w)
  # Zahlungen je Tag: Summe ueber die Anlagen (eine Reihe der Laenge 1 gilt fuer alle Tage), andere Laenge als n: keine;
  # seit 1.7.0 im Kern (dsh_flows_tag), dort auch die Sparplan-Kennung aelterer Ergebnisse. Unpassende
  # Laengen (ungleich und nicht 1, nur in von Hand veraenderten Ergebnissen) seit 1.7.0 mit der Meldung c.dash_flows in
  # allen Sprachen (Pruefung im Kern, dsh_flows_ok; bis 1.6.6 in R Wiederverwendung der kuerzeren Reihe, in Python und
  # Julia je ein anderer Fehler)
  fl <- lapply(x$report, function(a) as.numeric(a$flows))
  if (!as.logical(.Call(C_dsh_flows_ok, as.double(lengths(fl)), 1)))
    chk_stop("c.dash_flows", paste(lengths(fl), collapse = ", "))
  oz <- .Call(C_dsh_flows_tag, as.numeric(unlist(fl, use.names = FALSE)), n, length(fl), as.double(lengths(fl)),
              n + 2)
  flows <- oz[seq_len(n)]
  # seit 1.7.0 im Kern (aus_twr): Tagesrenditen wie in simulation() aus twr_index, aeltere Ergebnisse Zahlung
  # zum Tagesende; Einzahlungssumme und Index alter Form
  tw <- if (length(x$twr_index) == n) as.numeric(x$twr_index) else numeric(0)
  nr <- max(n - 1L, 0L)
  o <- .Call(C_aus_twr, as.double(c(w, flows, tw)), n, 1, length(tw), 1, 1, nr + 2 * n)
  all_r <- o[seq_len(nr)]
  filled <- if (length(x$filled) == n) as.logical(x$filled) else logical(n)
  r <- all_r[!filled[-1]]
  # Perioden je Jahr (seit 1.7.0 sl_kal_ppy, Regel 1: Renditen ohne aufgefuellte Tage je Jahr der Spanne)
  ppy <- if (!is.null(x$dates) && n >= 2 && length(r)) .Call(C_sl_kal_ppy, as.numeric(x$dates), c(0L, as.integer(!filled[-1])), 1L) else 365.25
  if (!(ppy > 0) || ppy == Inf) ppy <- 365.25
  ext <- if (!is.null(x$external_flows)) isTRUE(x$external_flows) else oz[n + 1L] == 1
  invested <- if (length(x$invested) == n) x$invested else o[nr + seq_len(n)]
  twr <- if (length(x$twr_index) == n) x$twr_index else o[nr + n + seq_len(n)]
  list(all_returns = all_r, returns = r, ppy = ppy, external_flows = ext, invested = invested, twr_index = twr)
}


#' Dashboard als PDF exportieren
#'
#' @param x Ein SimLevResult-Objekt
#' @param filename Zeichenkette: Pfad der PDF-Ausgabedatei
#' @param width Zahl: Breite in Zoll (seit 1.6.4: 3 bis 100)
#' @param height Zahl: Hoehe in Zoll (seit 1.6.4: 3 bis 100)
#' @param ... Weitere Argumente fuer plot.SimLevResult
#'
#' @export
#'
#' @examples
#' result <- simulation(data, strategy)
#' export_dashboard(result, "portfolio_dashboard.pdf")
#' @noRd
export_dashboard <- function(x, filename = "dashboard.pdf", 
                             width = 14, height = 10, ...) {
  # seit 1.6.4: Pruefung vor pdf(), damit keine fremde oder leere Datei entsteht
  fn <- "export_dashboard"
  if (!inherits(x, "SimLevResult")) chk_stop("klasse", fn, "x", "simulation()")
  chk_name1(filename, fn, "filename")
  chk_num1(width, fn, "width", lo = 3, hi = 100)
  chk_num1(height, fn, "height", lo = 3, hi = 100)
  chk_dots(names(list(...)) %||% character(0), c("style", "panels", "compare", "colors", "rolling_window"), fn)
  # seit 1.6.5: Ordner vorab pruefen (eine Meldung fuer alle Sprachen); in eine Zwischendatei zeichnen und
  # erst nach Erfolg nach filename kopieren (bis 1.6.4 blieb bei einem Fehler eine leere oder halbe Datei liegen und
  # ueberschrieb eine vorhandene); ein Grafikfehler (z. B. 3 x 3 Zoll) als Paketmeldung
  if (!dir.exists(dirname(filename))) chk_stop("c.dash_ordner", fn, dirname(filename))
  tmp <- tempfile(fileext = ".pdf")
  on.exit(unlink(tmp), add = TRUE)
  pdf(tmp, width = width, height = height)
  dev_pdf <- dev.cur()
  ok <- FALSE
  tryCatch({ plot(x, ...); ok <- TRUE },
           error = function(e) {
             dev.off(dev_pdf); dev_pdf <<- NULL
             if (grepl("figure margins too large|plot region too large|invalid graphics state", conditionMessage(e)))
               chk_stop("c.dash_zeichnen", fn, conditionMessage(e))
             stop(e)
           }, finally = if (!is.null(dev_pdf)) dev.off(dev_pdf))
  if (!file.copy(tmp, filename, overwrite = TRUE)) stop(chk_msg("c.m_export_dashboard", filename))
  message(sprintf("export_dashboard: Dashboard gespeichert in %s", filename))
}

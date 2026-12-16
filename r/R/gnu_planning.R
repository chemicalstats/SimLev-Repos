# =============================================================================
#  gnu_planning.R  —  Renditeannahmen, Laender-Bootstrap und Zielplanung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .period_gross()
# .Call-Huellen: src/b_gre.cpp (C_sl_ret_period_gross), registriert in src/init.cpp; Rechnung in slc_gre_ret.cpp,
#   slc_gre_ret.h (Kopien von core/).
# =============================================================================


#' Periodenrenditen aus Kursreihen
#' @keywords internal
#' @noRd
.period_gross <- function(df, columns, frequency, fn = NULL, land = NULL) {
  if (!is.null(fn)) df <- .sl_sort_date(df, fn)   # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert
  d <- .to_date(df$date, "data$date")
  if (!is.null(fn)) .e3_dates_sorted(d, fn, land)                  # seit 1.6.4: aufsteigend, ohne NA
  X <- matrix(vapply(columns, function(k) as.numeric(df[[k]]), numeric(length(d))), nrow = length(d))
  # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_period_gross): letzte Zeile je Kalenderperiode, Fortschreiben
  # (fuehrende Luecken bleiben), Pruefung der Periodenkurse, Quotienten, Perioden ueber eine Luecke, vollstaendige Zeilen
  # seit 1.7.0 keine Rendite ueber eine Nahtstelle der Episoden von regime_subset() (Hinweis)
  r <- .Call(C_sl_ret_period_gross, as.vector(as.double(unclass(d))), match(frequency, c("month", "quarter", "year")) + 1L, X,
             .sl_grenze(.sl_abschnitt(df)))
  de <- d[r$end]
  # seit 1.6.5: verwendete Periodenkurse endlich und > 0, sonst Fehler mit Spalte und Datum
  # (bis 1.6.4 still Renditen 0, negativ oder Inf)
  if (r$code == 1L) chk_stop("b1.niveau", fn %||% "portfolio_returns", columns[r$bad_col], format(de[r$bad_row]))
  # seit 1.6.5: Rendite ueber eine fehlende Periode entfaellt, mit Hinweis (bis 1.6.4 still
  # als eine Periode gezaehlt, z. B. Kurs Ende 2016 / Ende 2014 als Jahresrendite)
  if (r$gap_first > 0L)
    message(chk_msg("b1.periode_luecke", fn %||% "portfolio_returns", r$gap_n,
                    if (is.null(land)) "" else sprintf(" im Datensatz '%s'", land), format(de[r$gap_first]),
                    format(de[r$gap_first + 1L])))
  # seit 1.7.0 Lueckenregel: Renditen in und aus Perioden ohne eigenen Kurs entfallen (Hinweis je Spalte); angebrochene
  # Randperioden wie bisher mit Hinweis (erste Periode nur Basis, wenn sie mindestens eine halbe mittlere Periode lang
  # ist; letzte Periode angebrochen, wenn sie kuerzer ist als die Haelfte)
  fnm <- fn %||% "portfolio_returns"; wo <- if (is.null(land)) "" else sprintf(" im Datensatz '%s'", land)
  for (j in which(r$luecke > 0)) message(chk_msg("kal.luecke_periode", fnm, columns[j], wo, r$luecke[j]))
  de0 <- as.numeric(de); d0 <- as.numeric(d)
  if (length(de0) >= 3L && all(is.finite(de0)) && is.finite(d0[1L])) {
    sp <- diff(de0); h <- sum(sp) / length(sp) / 2
    if (de0[1L] - d0[1L] >= h) message(chk_msg("kal.rand_erste", fnm, format(de[1L]), wo))
    if (sp[length(sp)] < h) message(chk_msg("kal.rand_letzte", fnm, format(de[length(de)]), wo))
  }
  G <- r$G
  dimnames(G) <- list(NULL, columns)
  G
}

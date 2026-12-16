# =============================================================================
#  gnu_indicators.R  --  Indikatorbibliothek (Teil)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .IND_MASK  Modi der Handelstage im Kern (core/slk_ind_core.h, trading_mask)
#   .HANDEL
#   .ind_spalte_maske()
#   .ind_hinweis_werktage()
#   .ind_filled()
#   .svx_rv()
# .Call-Huellen: src/b_gka.cpp (C_gka_mask, C_sl_kal_spalte), registriert in src/init.cpp; Rechnung in
#   slc_gka_kal.cpp, slk_gka_handel.h (Kopien von core/).
# =============================================================================

# Modi der Handelstage im Kern (core/slk_ind_core.h, trading_mask)
.IND_MASK <- c(vektor = 0L, auto = 1L, filled = 2L, all = 3L)
# Zusatzregeln der Handelstage (seit 1.7.0, Bits; trading_mask): Handelstag nur mit Wert bzw. nur mit positivem Wert
.HANDEL <- c(keine = 0L, wert = 1L, positiv = 2L)

# Handelstage einer Spalte einer Tabelle mit den Hinweisen der Stufen (Indikatoren, series_trading_days): aufgefuellte
# Tage, Wochenendtage und Werktage mit unveraendertem Kurs. Seit 1.6.6 bei auffaellig vielen solchen Werktagen (mehr als
# 5 % der Werktage; Feiertage sind rund 3 %) ein eigener Hinweis auf eine ruhige Reihe statt "vermutlich Feiertage".
# Seit 1.7.0 ist eine Zeile ohne Kurs (NA, NaN) kein Handelstag (Regel "nur mit Wert", in allen Modi), mit Hinweis
# (Zeilen nach dem ersten Wert)
.ind_spalte_maske <- function(fn, col, xv, data, day, trading_days) {
  # seit 1.7.0 Rolle "stufe" (series_roles): der Wert gilt an jedem Tag bis zum naechsten (fehlende Werte mit dem
  # Vorwert, davor NA; Kern sl_kal_spalte); alle Zeilen mit Wert zaehlen, unabhaengig von trading_days, ohne Hinweise.
  # Ergebnis mit x (gefuellte Werte) und stufe = TRUE (Kalenderraster in .ind_call)
  if (identical(.sl_rolle(data, col), "stufe")) {
    xs <- .Call(C_sl_kal_spalte, as.numeric(xv), .ROLLEN[["stufe"]], 2L)
    mk <- .Call(C_gka_mask, xs, NULL, day, .IND_MASK[["all"]], .HANDEL[["wert"]])
    mk$x <- xs
    mk$stufe <- TRUE
    return(mk)
  }
  f <- .ind_filled(data, col, if (trading_days == "auto") day)
  if (trading_days == "filled" && is.null(f)) chk_stop("i1a.filled_fehlt", fn, col)
  mk <- .Call(C_gka_mask, xv, if (trading_days == "all") NULL else f, day, .IND_MASK[[trading_days]],
              .HANDEL[["wert"]])
  cn <- mk$counts
  if (cn[1L] > 0) message(if (is.null(attr(f, "ergaenzt"))) chk_msg("i1a.hinweis_filled", fn, col, cn[1L])
                          else chk_msg("bs.hinweis_filled_spalte", fn, col, cn[1L]))
  if (cn[2L] > 0) message(chk_msg("i1a.hinweis_wochenende", fn, col, cn[2L]))
  if (cn[3L] > 0) .ind_hinweis_werktage(fn, col, cn[3L], day, is.na(.sl_rolle(data, col)))
  if (cn[6L] > 0) message(chk_msg("i1a.hinweis_ohne_kurs", fn, col, cn[6L]))
  mk
}
# Hinweis zu Werktagen mit unveraendertem Kurs (Stufe 3); k Zahl dieser Werktage. Den Hinweis auf eine ruhige Reihe
# (seit 1.7.0 mit series_roles()) gibt es nur fuer eine Spalte ohne Rolle (ruhig = TRUE)
.ind_hinweis_werktage <- function(fn, col, k, day, ruhig = TRUE) {
  # seit 1.7.0 Werktage und Bedingung im Kern (research_vec op 62 Art 1 wie in signals)
  h <- .tsp_rv(1, day, c(0, k, 0, 0), 3L)
  if (ruhig && h[1L] == 1) message(chk_msg("bs.hinweis_ruhig", fn, col, k, as.integer(h[2L])))
  else message(chk_msg("i1a.hinweis_wiederholt", fn, col, k))
}

# Attribut filled der Tabelle fuer eine Spalte (logisch, eine Zeile je Zeile von data) oder NULL. Mit day (Tagesnummern
# der Zeilen; nur fuer den Modus "auto") seit 1.6.6 auch fuer eine Spalte ohne Eintrag in einem vorhandenen filled (z. B.
# eine Spalte aus series_align_macro()): alle Werktage zaehlen, Samstage und Sonntage nicht (nur bei Kalendertagsdaten
# mit Sonntagszeilen, sonst alle Zeilen); das Ergebnis traegt dann das Attribut "ergaenzt"
.ind_filled <- function(data, col, day = NULL) {
  f <- attr(data, "filled")
  if (is.null(f) || !is.matrix(f) || !is.logical(f) || nrow(f) != nrow(data)) return(NULL)
  if (!(col %in% colnames(f))) {
    if (is.null(day) || length(day) != nrow(data) || !nrow(data)) return(NULL)
    # Wochentag (floor(day) + 4) %% 7 (0 Sonntag ... 6 Samstag) seit 1.7.0 im Kern (research_vec op 65 Art 1)
    v <- as.logical(.svx_rv(1, day, NULL, length(day)))
    return(structure(v, ergaenzt = TRUE))
  }
  v <- f[, col]
  if (anyNA(v)) return(NULL)
  unname(v)
}

# Kernrechnungen von indicators, svg und regime_hmm (seit 1.7.0, research_vec op 65; Arten in
# core/slk_iba_verteiler.h bei research_vec)
.svx_rv <- function(art, x, par, nout) .research_vec(65L, as.double(x), c(art, par), nout)

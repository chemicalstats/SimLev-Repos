# =============================================================================
#  por_indicators.R  --  Indikatorbibliothek (Teil)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .ind_mask_gemeinsam()
# .Call-Huellen: src/b_gka.cpp (C_gka_mask_gemeinsam), registriert in src/init.cpp; Rechnung in slk_gka_handel.h
#   (Kopien von core/).
# =============================================================================


# Gemeinsame Handelstage mehrerer Spalten (seit 1.7.0; Kern trading_mask_gemeinsam): X Liste der Werte je Spalte oder
# NULL (nur Modus "filled"/"all" ohne Regel), filled Liste je Spalte (NULL = ohne filled); Modus "filled": eine Spalte
# ohne filled zaehlt ueberall. Logischer Vektor der Laenge n
.ind_mask_gemeinsam <- function(n, X, filled, day, mode, regel = "keine")
  .Call(C_gka_mask_gemeinsam, as.integer(n), X, filled, day, .IND_MASK[[mode]], .HANDEL[[regel]])

# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_fmin_msg()


# Texte von fcn1 (do_fmin) mit R's Uebersetzung (Warnungen der Rueckrechnung in backcast_fit wie stats::optimize)
.sl_fmin_msg <- function(i)
  switch(i, gettext("NA replaced by maximum positive value", domain = "stats"),
         gettext("NA/Inf replaced by maximum positive value", domain = "stats"),
         gettext("invalid function value in 'optimize'", domain = "stats"))

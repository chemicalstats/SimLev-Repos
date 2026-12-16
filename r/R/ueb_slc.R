# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Diese Datei enthaelt:
#   .sl_check_seed()


# Seed pruefen: ganze Zahl mit |seed| < 2^53 (kein Faktor); liefert double. Seit 1.6.4 ohne Eingabewert in der
# Meldung (bis 1.6.3 "(erhalten: <Wert>)" in der Darstellung der Sprache);
# mit dem Namen fn der Funktion (Baustein ut1.seed; bis dahin "seed: ganze Zahl erwartet")
.sl_check_seed <- function(seed, fn = "simlev_seed") {
  ok <- is.numeric(seed) && !is.factor(seed) && length(seed) == 1L && !is.na(seed) && is.finite(seed) &&
    seed == trunc(seed) && abs(seed) < 2^53
  if (!ok) chk_stop("ut1.seed", fn)
  as.double(seed)
}

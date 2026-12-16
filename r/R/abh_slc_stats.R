# Huellen der Statistikwege der C-Bibliothek slc (SimLev core) (Teil).
#
# Diese Datei enthaelt:
#   .sl_st_warn()

.sl_st_warn <- function(msg, call) warning(simpleWarning(msg, call))

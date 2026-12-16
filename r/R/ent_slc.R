# Huellen der C-Bibliothek slc (SimLev core) fuer Zufallszustand, Stroeme, Threads und Speicher (Teil).
#
# Diese Datei enthaelt:
#   .sl_global_check()  G benutzen (nie innerhalb einer parallelen Einheit)


# ── Zustand, Stroeme ─────────────────────────────────────────────

# G benutzen (nie innerhalb einer parallelen Einheit)
.sl_global_check <- function() {
  if (isTRUE(.sl_state$in_unit))
    stop("interner Fehler: globaler Zufallszustand in paralleler Einheit", call. = FALSE)
  if (is.null(.sl_state$rng) || (!isTRUE(.sl_state$fest) && !identical(.sl_state$pid, Sys.getpid())))
    .sl_state$rng <- .sl_entropy_state()   # seit 1.7.0 auch im Kindprozess ohne festen Startwert
  invisible(TRUE)
}

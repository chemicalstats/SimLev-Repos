# Prüfzugang IPR: interne Funktionen, die nur die Tests rufen.

# Hinweise "experimentell" wieder zeigen wie in einer neuen Sitzung (Prueffaelle: jeder Fall zeigt den Hinweis)
.sl_experimentell_neu <- function() {
  .sl_state$experimentell <- NULL
  invisible(NULL)
}

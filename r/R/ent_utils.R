# ent_utils.R  —  interne Hilfen (Operator %||% fuer NULL-Ersatzwerte)

.num_n <- function(a, b) if (length(a) && length(b)) max(length(a), length(b)) else 0L

# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra und Glaettung (Teil).
#
# Diese Datei enthaelt:
#   .sl_dmat()  double-Matrix (Vektor als Spaltenmatrix), dimnames bleiben

# double-Matrix (Vektor als Spaltenmatrix), dimnames bleiben
.sl_dmat <- function(x) {
  if (!is.matrix(x)) x <- matrix(as.double(x), ncol = 1L)
  else if (!is.double(x)) storage.mode(x) <- "double"
  x
}

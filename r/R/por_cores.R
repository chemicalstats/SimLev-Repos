# R-Huellen der C++-Kerne (src/*.cpp).
#
# Seit 0.5.0 ohne Rcpp: Die Kerne sind ueber R's C-Schnittstelle angebunden
# (src/simlev_capi.h, Registrierung in src/init.cpp). NAMESPACE laedt die
# Routinen mit useDynLib(SimLev, .registration = TRUE, .fixes = "C_"); jede
# registrierte Routine <name> steht in R als C_<name> bereit. Die Huellen
# entsprechen den frueheren, von Rcpp::compileAttributes() erzeugten
# (RcppExports.R): gleiche Argumente und Standardwerte, Funktionen ohne
# Rueckgabewert liefern unsichtbar NULL.
#
# Die Rechnung der Kerne steht in den geteilten Dateien slk_*.h, kanonisch in core/ (Kopien
# in src/ ueber core/sync.py). Die frueheren Bootstrap-, DCC-
# und MS-GARCH-Kerne (bootstrap_core.cpp, dependence_core.cpp, ms_garch.c) und
# die C-Uebernahmen (vendor_*) sind seit 1.0.0 entfallen; ihre Aufgaben rechnet die
# C-Bibliothek slc (R/slc*.R).


.qp_box_simplex <- function(Q, cvec, lo, hi, w0, L, maxit, tol) {
  .Call(C_qp_box_simplex, Q, cvec, lo, hi, w0, L, maxit, tol)
}

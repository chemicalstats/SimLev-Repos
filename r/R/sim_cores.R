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


# Tagesschleife des NAV von wrapper_nav() (seit 1.5.1): list(bad (0 oder erster Tag ohne Anteilswert), nav, gross,
# fee, perf_fee, perf_paid, hwm)
.wrapper_nav_core <- function(G, day, yr, fee, pf, S, d0)
  .Call(C_wrapper_nav_core, as.numeric(G), as.numeric(day), as.integer(yr), as.numeric(fee), as.numeric(pf),
        as.numeric(S), as.numeric(d0))

# Zugang zum Tarifkern (core/slk_sim_tariff.h): seit 1.7.0 fuer .tariff_x, .tariff_income_tax, .tariff_soli,
# .tariff_marginal und .tariff_examples, dazu der Zufallsvergleich tariff_fuzz.R (Orakel tests/werkzeuge/gleichlauf/
# tariff_ref.R); mode 1 ESt, 2 Soli, 3 Jahresabschluss, 4 x nach § 32a, 5 Grenzsteuersatz, 6 Beispielwerte
.wd_tariff_check <- function(par, x, mode) .Call(C_wd_tariff_check, as.numeric(par), x, as.integer(mode))

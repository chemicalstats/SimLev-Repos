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



# Die Tagesengine von simulation() laeuft direkt ueber .Call(C_sim_engine_run) (Eingabe .sim_engine_input in R/sim_engine.R)
# (src/b_sim.cpp, Kern slk_sim_engine.h); die frueheren Engine-Kerne simulation_core, fifo_core und
# tax_core mit ihren Huellen sind seit 1.4.0 entfallen.

# ── Entnahme (src/b_ent.cpp) ───────────────────────────────────────

# Schneller Entnahme-Kern ueber viele Pfade (withdrawal_simulation())
.wd_simulate <- function(R, INF, CAPE, BASE, ppy, rule, rp, start_timing, start_value, income_real,
                         tax_on, tax_rate, tfs, spb_annual, vp_on, cost, basis_ratio, loss0, keep,
                         lot_n = as.numeric(c()), lot_basis = as.numeric(c()),
                         lot_vp = as.numeric(c()), lot_group = as.integer(c()),
                         spb_first = -1.0, horizon_end = FALSE, tariff_par = as.numeric(c()),
                         zve = as.numeric(c())) {
  r <- .Call(C_wd_simulate, R, INF, CAPE, BASE, ppy, rule, rp, start_timing, start_value, income_real,
             tax_on, tax_rate, tfs, spb_annual, vp_on, cost, basis_ratio, loss0, keep,
             lot_n, lot_basis, lot_vp, lot_group, spb_first, horizon_end, tariff_par, zve)
  if (!length(tariff_par)) r$tariff_years <- NULL   # Jahreszeilen nur mit Tarifweg (sonst Liste wie bisher)
  r
}

# Auswertung je Pfad (seit 1.5.0, core/slk_ent_withdrawal.h): Kennzahlen der Entnahmen (Liste mean_spending,
# min_spending, spending_drawdown, ce_spending, total_spending; H = NULL oder Horizont je Pfad), Perfect Withdrawal
# Rate (Liste pwr, status 0/1 nicht endlich/2 Median < 0.5/3 negativ, path), Jahresprodukte je ppy Perioden und
# Jahreszeilen des Tarifwegs ohne Jahre NA (Matrix: Pfad, dann die 25 Zeilen von core$tariff_years)
.wd_metrics <- function(sp, nfy, H, gamma, start_value)
  .Call(C_wd_metrics, sp, as.integer(nfy), H, as.numeric(gamma), as.numeric(start_value))
.wd_pwr <- function(AR, legacy, H = NULL) .Call(C_wd_pwr, AR, as.numeric(legacy), H)
.wd_tariff_compact <- function(M, ny) .Call(C_wd_tariff_compact, M, as.integer(ny))

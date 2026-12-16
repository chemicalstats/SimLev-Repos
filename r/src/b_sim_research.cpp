/* r/src/b_sim_research.cpp -- .Call-Hüllen der Rechenarten des Bereichs SIM (Registrierung in init.cpp). */

#include "simlev_capi.h"
#include "slk_sim_research.h"

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_sim_research.h), je Rechenart eine .Call-Huelle
// mit benannten Argumenten (Rahmen sl::rv_call in simlev_capi.h; registriert in init.cpp; R-Seite in
// R/sim_validate.R, R/sim_withdrawal.R, R/sim_tax_tariff.R, R/sim_evaluate.R und R/sim_simulation.R). Eigene
// Uebersetzungseinheit neben b_sim.cpp, damit die Engine-Einheit unveraendert bleibt.
// ---------------------------------------------------------------------------

// Saetze von .tax_rates (op 36): rate, church_tax (NaN = keine Angabe), guenstigerpruefung 0/1, marginal (NaN = keine
// Angabe), include_soli 0/1, soli_rate, tariff_on 0/1 -> out 8 (tax_rate, marginal, soli_rate, effective, church_k,
// soli_factor, personal, Fall)
extern "C" SEXP C_sim_tax_rates(SEXP s_rate, SEXP s_church_tax, SEXP s_guenstigerpruefung, SEXP s_marginal,
                                SEXP s_include_soli, SEXP s_soli_rate, SEXP s_tariff_on, SEXP s_nout) {
  return sl::rv_call("sim_tax_rates", 36, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[7] = {sl::as_double(s_rate), sl::as_double(s_church_tax), sl::as_double(s_guenstigerpruefung), sl::as_double(s_marginal), sl::as_double(s_include_soli), sl::as_double(s_soli_rate), sl::as_double(s_tariff_on)};
    return simlev::rv_op_36(0, nullptr, 7, par, nout, out, nullptr);
  });
}

// Satz der Abgeltungsteuer mit Kirchensteuer (op 57 Art 13): church_k (Kirchensteuer als Anteil) -> out 1 (0,25 / (1 +
// 0,25 church_k))
extern "C" SEXP C_sim_flat_tax_rate(SEXP s_church_k, SEXP s_nout) {
  return sl::rv_call("sim_flat_tax_rate", 57, s_nout,
                     [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
    const double par[2] = {13, sl::as_double(s_church_k)};
    return simlev::rv_wd_13(0, nullptr, 2, par, nout, out);
  });
}

// Differenz von tax_tariff_compare (op 62 Art 5): x = (a (n), b (n)) -> out n (b - a)
extern "C" SEXP C_sim_tariff_diff(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("sim_tariff_diff", 62, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {5, sl::as_double(s_n)};
    return simlev::rv_tsp_5(nx, x, 2, par, nout, out);
  });
}

// Zahlen des Steuerberichts von simulation() (op 64 Art 0): x = (bonus (n), used_total, rate, annual, remaining, gains,
// losses) -> out n + 3 (100 bonus, Ersparnis, genutzter Pauschbetrag, Saldo)
extern "C" SEXP C_sim_tax_report(SEXP s_x, SEXP s_n, SEXP s_nout) {
  return sl::rv_call("sim_tax_report", 64, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[2] = {0, sl::as_double(s_n)};
    return simlev::rv_eng_0(nx, x, 2, par, nout, out);
  });
}

// Kennzahlen von summary.SimLevResult (op 64 Art 1): x = (Zahlungen des Starttags (n), worth[1], worth[N], twr[N],
// invested[1], invested[N]), n_days, external_flows 0/1, mit_invested 0/1 -> out 4 (Jahre, Startkapital, Gesamtrendite,
// Rendite auf das Eingezahlte)
extern "C" SEXP C_sim_summary(SEXP s_x, SEXP s_n, SEXP s_n_days, SEXP s_external_flows, SEXP s_mit_invested, SEXP s_nout) {
  return sl::rv_call("sim_summary", 64, s_x, s_nout, [&](int64_t nx, const double* x, int64_t nout, double* out) {
    const double par[5] = {1, sl::as_double(s_n), sl::as_double(s_n_days), sl::as_double(s_external_flows), sl::as_double(s_mit_invested)};
    return simlev::rv_eng_1(nx, x, 5, par, nout, out);
  });
}

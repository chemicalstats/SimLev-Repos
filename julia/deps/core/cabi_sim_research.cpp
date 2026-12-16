/* core/cabi_sim_research.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich SIM (Rahmen core/cabi_iho.h);
 * eigene Uebersetzungseinheit neben cabi_sim.cpp, damit die Engine-Einheit unveraendert bleibt */
#include "cabi_iho.h"
#include "slk_sim_research.h"

/* Rechenarten des Bereichs, je Rechenart eine Funktion mit benannten Argumenten
 * (Kern in core/slk_sim_research.h, par[] in der Belegung aus core/README.md). Laengen hinter dem Feld: n_x, cap_out (Laenge
 * von out); die Abmessungen prueft der Kern (interner Fehler, Code 1). */

/* Saetze von .tax_rates (op 36): rate, church_tax (NaN = keine Angabe), guenstigerpruefung 0/1, marginal (NaN = keine
 * Angabe), include_soli 0/1, soli_rate, tariff_on 0/1 -> out 8 (tax_rate, marginal, soli_rate, effective, church_k,
 * soli_factor, personal, Fall) */
SIMLEV_C_EXPORT int simlev_c_sim_tax_rates(double rate, double church_tax, double guenstigerpruefung, double marginal,
                                           double include_soli, double soli_rate, double tariff_on, double* out,
                                           int64_t cap_out) {
    const double par[7] = {rate, church_tax, guenstigerpruefung, marginal, include_soli, soli_rate, tariff_on};
    return cabi::rv_run("sim_tax_rates", 36, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_op_36(0, nullptr, 7, par, cap_out, out, nullptr); });
}

/* Satz der Abgeltungsteuer mit Kirchensteuer (op 57 Art 13): church_k (Kirchensteuer als Anteil) -> out 1 (0,25 / (1 +
 * 0,25 church_k)) */
SIMLEV_C_EXPORT int simlev_c_sim_flat_tax_rate(double church_k, double* out, int64_t cap_out) {
    const double par[2] = {13, church_k};
    return cabi::rv_run("sim_flat_tax_rate", 57, false, nullptr, 0, out, cap_out,
                        [&] { return simlev::rv_wd_13(0, nullptr, 2, par, cap_out, out); });
}

/* Differenz von tax_tariff_compare (op 62 Art 5): x = (a (n), b (n)) -> out n (b - a) */
SIMLEV_C_EXPORT int simlev_c_sim_tariff_diff(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[2] = {5, n};
    return cabi::rv_run("sim_tariff_diff", 62, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_tsp_5(n_x, x, 2, par, cap_out, out); });
}

/* Zahlen des Steuerberichts von simulation() (op 64 Art 0): x = (bonus (n), used_total, rate, annual, remaining, gains,
 * losses) -> out n + 3 (100 bonus, Ersparnis, genutzter Pauschbetrag, Saldo) */
SIMLEV_C_EXPORT int simlev_c_sim_tax_report(const double* x, int64_t n_x, double n, double* out, int64_t cap_out) {
    const double par[2] = {0, n};
    return cabi::rv_run("sim_tax_report", 64, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_eng_0(n_x, x, 2, par, cap_out, out); });
}

/* Kennzahlen von summary.SimLevResult (op 64 Art 1): x = (Zahlungen des Starttags (n), worth[1], worth[N], twr[N],
 * invested[1], invested[N]), n_days, external_flows 0/1, mit_invested 0/1 -> out 4 (Jahre, Startkapital, Gesamtrendite,
 * Rendite auf das Eingezahlte) */
SIMLEV_C_EXPORT int simlev_c_sim_summary(const double* x, int64_t n_x, double n, double n_days, double external_flows,
                                         double mit_invested, double* out, int64_t cap_out) {
    const double par[5] = {1, n, n_days, external_flows, mit_invested};
    return cabi::rv_run("sim_summary", 64, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_eng_1(n_x, x, 5, par, cap_out, out); });
}

/* Offene Lots wie Engine::open_lots_out (op 64 Art 2): x = (Datum, Rest, Preis, vp (je n), mit has_vp 1 dazu has (n))
 * -> out 1 + 4 n (Zahl k, dann Datum, Rest, Preis, vp der offenen Lots) */
SIMLEV_C_EXPORT int simlev_c_sim_open_lots(const double* x, int64_t n_x, double n, double has_vp, double* out,
                                           int64_t cap_out) {
    const double par[3] = {2, n, has_vp};
    return cabi::rv_run("sim_open_lots", 64, true, x, n_x, out, cap_out,
                        [&] { return simlev::rv_eng_2(n_x, x, 3, par, cap_out, out); });
}

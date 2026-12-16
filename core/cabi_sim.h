/* core/cabi_sim.h – innere Funktionen der C-ABI-Hülle des Bereichs SIM (Rahmen core/cabi_iho.h)
 *
 * core/cabi_sim.cpp übersetzt die Rechenfunktionen der Engine (slk_sim_*.h) und enthält ihre Aufrufe ohne Prüfung
 * der Eingaben (cabi_sim_*, Rümpfe der früheren Exporte gleichen Namens mit simlev_c_). Die exportierten Funktionen
 * simlev_c_* mit den Prüfungen (Handle, Anlagenindex, Länge jedes Felds, Platz jeder Ausgabe; Eingänge der Engine
 * über core/slc_sim_eingang.h) stehen in core/cabi_sim_eingang.cpp, das die Engine-Köpfe nicht einbindet und nur
 * diese Deklarationen kennt; Größen im Engine-Objekt und im Ergebnis der Auswertung liefern die Auskunftsfunktionen.
 * Getrennte Übersetzungseinheiten, weil zusätzlicher Code in der Einheit der Rechenfunktionen die Entscheidungen des
 * Inliners dort verschiebt (Wachstumsbudget je Einheit) und damit deren Maschinencode ändert. Nicht exportiert
 * (Sichtbarkeit hidden, C++-Bindung: eine abweichende Parameterliste fällt beim Binden auf).
 */
#ifndef CABI_SIM_H
#define CABI_SIM_H

#include <cstdint>

#if defined(__GNUC__)
#define SIMLEV_C_INNEN __attribute__((visibility("hidden")))
#else
#define SIMLEV_C_INNEN
#endif

/* Rechnung ohne Prüfung; Parameter und Rückgabe wie die gleichnamigen Exporte vor der Prüfung der Längen */
SIMLEV_C_INNEN int cabi_sim_wrapper_nav(int64_t n, const double* G, const double* day, const int64_t* yr, double fee,
                                        double pf, double S, double d0, double* nav, double* gross, double* fee_t,
                                        double* acc, double* paid, double* hwm, int64_t* bad);
SIMLEV_C_INNEN int cabi_sim_wd_tariff_check(const double* par, int64_t npar, const double* x, int64_t nx, int64_t mode,
                                            double* out);
SIMLEV_C_INNEN int cabi_sim_engine_run(void* h, int64_t n, int64_t na, const double* day, const double* const* prices,
                                       const double* const* sig_buy, const double* const* sig_sell,
                                       const double* const* event_w, const double* const* base_rates,
                                       const int32_t* ai, const double* ad, const int32_t* ci, const double* cd,
                                       const double* fees, const double* tot0, const double* tariff_par,
                                       int64_t n_tariff_par, const double* zve, int64_t n_zve, double* const* reports,
                                       const int32_t* pi, const double* pd, const double* start, const int32_t* filled,
                                       const int32_t* event, int64_t d_nd, const double* d_days,
                                       const int32_t* d_dcode, int64_t b_nd, const double* b_days,
                                       const int32_t* b_dcode, int32_t* flags_out);
SIMLEV_C_INNEN int cabi_sim_run_prepared(void* h, void* he, int64_t n, int64_t na, const double* day,
                                         const double* const* prices, const double* const* sig_buy,
                                         const double* const* sig_sell, const double* const* event_w,
                                         const double* const* base_rates, const int32_t* ai, const double* ad,
                                         const int32_t* ci, const double* cd, const double* fees,
                                         const double* tot0, const double* tariff_par, int64_t n_tariff_par,
                                         const double* zve, int64_t n_zve, double* const* reports,
                                         const int32_t* pi, const double* pd, const double* start,
                                         const int32_t* filled, const int32_t* event, int64_t d_nd,
                                         const double* d_days, const int32_t* d_dcode, int64_t b_nd,
                                         const double* b_days, const int32_t* b_dcode, int32_t* flags_out,
                                         const double* ev_day, const int32_t* ev_filled, const double* sc,
                                         const double* rf, int64_t n_rf, int32_t rf_ok, int64_t* cnt);
SIMLEV_C_INNEN int cabi_sim_dates_flags(int64_t n, const double* dates, const int32_t* si, double start, int64_t nd,
                                        const double* days, const int32_t* dcode, int32_t liquidate, int32_t* out);
SIMLEV_C_INNEN void cabi_sim_engine_counts(void* h, double* status, double* totals, int64_t* nlots, int64_t* nsells,
                                           int64_t* ntaxes, int32_t* px_changed, int64_t* cnt, double* scal,
                                           int32_t* err_code, double* err_d0);
SIMLEV_C_INNEN void cabi_sim_engine_lots(void* h, int64_t a, double* out);
SIMLEV_C_INNEN void cabi_sim_engine_sells(void* h, int64_t a, double* out);
SIMLEV_C_INNEN void cabi_sim_engine_taxes(void* h, int64_t a, double* out);
SIMLEV_C_INNEN void cabi_sim_engine_prices(void* h, int64_t a, double* out);
SIMLEV_C_INNEN void cabi_sim_engine_events(void* h, int32_t* ints, double* dbls, int32_t* years, double* vals);
SIMLEV_C_INNEN void cabi_sim_engine_rows(void* h, double* rows, double* ks);
SIMLEV_C_INNEN int cabi_sim_eval_run(void* h, int64_t n, int64_t na, const double* const* total,
                                     const double* const* flows, const double* const* worth,
                                     const double* const* money, const double* const* price, const double* day,
                                     const int32_t* filled, const double* sc, const double* status_money,
                                     const double* n_buys, const double* n_sells, const double* rf, int64_t n_rf,
                                     int32_t rf_ok, int64_t* cnt);
SIMLEV_C_INNEN void cabi_sim_eval_get(void* h, double* tw, double* twr, double* inv, double* dd, double* scal,
                                      int32_t* ints, double* stats, double* buys, double* sells, int32_t* why_i,
                                      double* why_v, int32_t* um_i, double* um_v, int32_t* msg_c, double* msg_v,
                                      int32_t* err_phase);
SIMLEV_C_INNEN int cabi_sim_xirr(int64_t n, const double* t, const double* amount, double end_value, double horizon,
                                 double* value, int32_t* wcodes, int64_t cap, int64_t* nw);

/* Auskunft für die Prüfungen. Engine-Objekt h (nicht NULL): was 0 Zahl der Anlagen, wenn h das Ergebnis eines Laufs
 * trägt (je Anlage Lots, Verkäufe, Steuerbuchungen und Kursreihe), sonst -1; je Anlage a (0 <= a < Zahl) 1 Lots,
 * 2 Verkäufe, 3 Steuerbuchungen, 4 Werte der Kursreihe (ohne Split 0); 5 Ereignisse, 6 Ganzzahlen und 7 Werte der
 * Ereignisse, 8 Jahreszeilen, 9 KiSt-Salden. */
SIMLEV_C_INNEN int64_t cabi_sim_engine_groesse(const void* h, int was, int64_t a);
/* Ergebnis der Auswertung h (nicht NULL): was 0 total_worth, 1 twr_index, 2 invested, 3 drawdowns, 4 buys, 5 sells,
 * 6 Zeilen von undefined_metrics, 7 Warnungen */
SIMLEV_C_INNEN int64_t cabi_sim_eval_groesse(const void* h, int was);

#endif

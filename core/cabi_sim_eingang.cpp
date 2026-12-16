/* core/cabi_sim_eingang.cpp – exportierte Funktionen simlev_c_* der Julia-Bindung, Bereich SIM (Rahmen core/cabi_iho.h)
 *
 * Jeder Export prüft vor jeder Arbeit Handle (nicht NULL), Anlagenindex, Länge jedes Eingabefelds und Platz jedes
 * Ausgabefelds (Länge hinter dem Feld) und ruft erst dann die innere Funktion gleichen Namens mit cabi_sim_ statt
 * simlev_c_ (core/cabi_sim.cpp, Deklarationen in core/cabi_sim.h), die die Rechenfunktionen der Engine aufruft. Die
 * Längen der Eingänge der Engine, ihrer Vorbereitung und Auswertung prüft der Kern (core/slc_sim_eingang.h, dieselben
 * Prüfungen wie für R und Python); Handle, Index und Platz der Ergebnisse prüft diese Datei, die Größen im
 * Engine-Objekt und im Ergebnis der Auswertung liefern cabi_sim_engine_groesse und cabi_sim_eval_groesse, die festen
 * Werte je Eintrag simlev_c_flat_layout (core/cabi_iho.cpp). Diese Einheit bindet die Engine-Köpfe nicht ein (Grund
 * der Teilung in core/cabi_sim.h). Fehler als BADCALL (Code 5); Texte wie die Prüfhilfen des Kerns (slc_pruef_len,
 * slc_pruef_cap, slc_pruef_bereich in slc_gkx_internal.h).
 */
#include "cabi_iho.h"
#include "cabi_sim.h"
#include "slc_sim_eingang.h"

SIMLEV_C_EXPORT int64_t simlev_c_flat_layout(int64_t k);   /* core/cabi_iho.cpp */

namespace {

/* Werte je Eintrag (simlev_c_flat_layout): TT_N, TR_N, ST_N, status_out, lots_out, sells_out, taxes_out, events_out */
enum Lage { L_TT_N = 4, L_TR_N = 8, L_ST_N = 9, L_STATUS = 10, L_LOTS = 11, L_SELLS = 12, L_TAXES = 13, L_EV_INTS = 14,
            L_EV_DBLS = 15 };
int64_t lage(Lage k) { return simlev_c_flat_layout(k); }

void len(const char* fn, const char* feld, int64_t ist, int64_t soll) {
    if (ist != soll)
        cabi::badcall("interner Fehler: %s: %s hat %lld statt %lld Werte", fn, feld, (long long) ist, (long long) soll);
}
void cap(const char* fn, const char* feld, int64_t ist, int64_t soll) {
    if (ist < soll)
        cabi::badcall("interner Fehler: %s: %s hat %lld statt mindestens %lld Werte", fn, feld, (long long) ist,
                      (long long) soll);
}
/* Ausgabefeld p mit Platz n (bzw. Eingabefeld fester Mindestlänge): NULL nur mit n = 0; mindestens soll (auch bei
 * NULL) */
void platz(const char* fn, const char* feld, const void* p, int64_t n, int64_t soll) {
    if (p == nullptr) len(fn, feld, n, 0);
    cap(fn, feld, p != nullptr ? n : 0, soll);
}
/* Eingabefeld p mit n Werten: NULL nur mit n = 0; genau soll Werte (Pflichtfeld: auch bei NULL) */
void ein(const char* fn, const char* feld, const void* p, int64_t n, int64_t soll, bool pflicht) {
    len(fn, feld, n, p != nullptr || pflicht ? soll : 0);
    if (p == nullptr && pflicht) len(fn, feld, 0, soll);
}
void* handle(void* h, const char* fn, const char* arg) {
    if (h == nullptr) cabi::badcall("interner Fehler: %s: %s ist NULL", fn, arg);
    return h;
}
/* Zahl der Anlagen eines Engine-Objekts mit dem Ergebnis eines Laufs (sonst ohne Lauf oder nach einer abgewiesenen
 * Eingabe: Fehler) */
int64_t ergebnis(void* h, const char* fn) {
    const int64_t na = cabi_sim_engine_groesse(handle(h, fn, "h"), 0, 0);
    if (na < 0) cabi::badcall("interner Fehler: %s: kein Ergebnis eines Laufs im Handle", fn);
    return na;
}
/* Anlagenindex a (0-basiert) */
void index(const char* fn, int64_t a, int64_t na) {
    if (a < 0 || a >= na)
        cabi::badcall("interner Fehler: %s: a = %lld außerhalb [0, %lld)", fn, (long long) a, (long long) na);
}
/* Status einer Prüfung des Kerns: Fehler mit dessen Text */
void kern(const sl_ctx& cx, int st) {
    if (st != SL_OK) cabi::badcall("%s", cx.msg);
}

sl_sim_feld feld(const void* p, int64_t n) { return sl_sim_feld{p != nullptr, n}; }
/* Zeigerfeld p mit np Zeigern, n_je gemeinsame Länge (von der Bindung); die Zeiger liest nur, wenn np die erwartete
 * Zahl ist (sonst meldet der Kern np) */
template <class T> sl_sim_zeiger zeiger(const T* const* p, int64_t np, int64_t n_je, int64_t zahl) {
    sl_sim_zeiger z{p != nullptr, np, 0, n_je};
    if (p != nullptr && np == zahl)
        for (int64_t a = 0; a < np; a++) z.k += p[a] != nullptr;
    return z;
}

/* Eingabe der Engine aus den Argumenten von simlev_c_engine_run und simlev_c_run_prepared */
sl_sim_engine_ein engine_ein(int64_t n, int64_t na, const double* const* prices, int64_t np_prices, int64_t n_prices,
                             const double* const* sig_buy, int64_t np_sig_buy, int64_t n_sig_buy,
                             const double* const* sig_sell, int64_t np_sig_sell, int64_t n_sig_sell,
                             const double* const* event_w, int64_t np_event_w, int64_t n_event_w,
                             const double* const* base_rates, int64_t np_base_rates, int64_t n_base_rates,
                             const int32_t* ai, int64_t n_ai, const double* ad, int64_t n_ad, const int32_t* ci,
                             int64_t n_ci, const double* cd, int64_t n_cd, const double* fees, int64_t n_fees,
                             const double* tot0, int64_t n_tot0, const double* tariff_par, int64_t n_tariff_par,
                             const double* zve, int64_t n_zve, double* const* reports, int64_t np_reports,
                             int64_t cap_reports, const int32_t* pi, int64_t n_pi, const double* pd, int64_t n_pd,
                             const double* start, int64_t n_start, const int32_t* filled, int64_t n_filled,
                             const int32_t* event, int64_t n_event, int64_t d_nd, const double* d_days,
                             const int32_t* d_dcode, int64_t n_d_dcode, int64_t b_nd, const double* b_days,
                             const int32_t* b_dcode, int64_t n_b_dcode) {
    sl_sim_engine_ein e;
    e.n = n; e.na = na;
    const int64_t na5 = na >= 0 && na <= INT64_MAX / 5 ? 5 * na : -1;
    e.price = zeiger(prices, np_prices, n_prices, na); e.sig_buy = zeiger(sig_buy, np_sig_buy, n_sig_buy, na);
    e.sig_sell = zeiger(sig_sell, np_sig_sell, n_sig_sell, na); e.event_w = zeiger(event_w, np_event_w, n_event_w, na);
    e.base_rates = zeiger(base_rates, np_base_rates, n_base_rates, na);
    e.reports = zeiger(reports, np_reports, cap_reports, na5);
    e.ai = feld(ai, n_ai); e.ad = feld(ad, n_ad); e.ci = feld(ci, n_ci); e.cd = feld(cd, n_cd);
    e.fees = feld(fees, n_fees); e.tot0 = feld(tot0, n_tot0);
    e.tariff_par = feld(tariff_par, n_tariff_par); e.zve = feld(zve, n_zve);
    e.pi = pi; e.n_pi = n_pi; e.pd = feld(pd, n_pd); e.start = feld(start, n_start);
    e.filled = feld(filled, n_filled); e.event = feld(event, n_event);
    e.d_days = feld(d_days, d_nd); e.d_dcode = feld(d_dcode, n_d_dcode);
    e.b_days = feld(b_days, b_nd); e.b_dcode = feld(b_dcode, n_b_dcode);
    return e;
}

}  // namespace

/* NAV eines Fonds-Wrappers (seit 1.5.1; slk_sim_wrapper.h, wrapper_nav_core): G, day (n_day), yr (n_yr), je n
 * Werte (geprueft im Kern), fee, pf, S, d0 -> nav, gross, fee_t, acc, paid, hwm (je n); *bad = -1 oder erster Tag
 * (0-basiert) ohne Anteilswert */
SIMLEV_C_EXPORT int simlev_c_wrapper_nav(int64_t n, const double* G, const double* day, int64_t n_day,
                                         const int64_t* yr, int64_t n_yr, double fee, double pf, double S, double d0,
                                         double* nav, double* gross, double* fee_t, double* acc, double* paid,
                                         double* hwm, int64_t* bad) {
    const int rc = cabi::run([&] {
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_wrapper_nav(&cx, n, n_day, n_yr));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_wrapper_nav(n, G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm, bad);
}

/* Tarifkern je Wert (R .wd_tariff_check): par npar Werte; x n_x Werte (nx, mode 3: 5 nx), out cap_out Plaetze (nx,
 * mode 3: TR_N nx, mode 6: 4 nx) */
SIMLEV_C_EXPORT int simlev_c_wd_tariff_check(const double* par, int64_t npar, const double* x, int64_t n_x, int64_t nx,
                                             int64_t mode, double* out, int64_t cap_out) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_wd_tariff_check";
        if (par == nullptr && npar > 0) len(fn, "par", 0, npar);
        if (nx < 0 || mode < 1 || mode > 6) cabi::badcall("wd_tariff_check: Abmessungen passen nicht");
        const int64_t kx = mode == 3 ? 5 : 1, ko = mode == 3 ? lage(L_TR_N) : mode == 6 ? 4 : 1;
        if (nx > INT64_MAX / ko)
            cabi::badcall("interner Fehler: %s: Länge von out nicht darstellbar (%lld x %lld)", fn,
                          (long long) nx, (long long) ko);
        ein(fn, "x", x, n_x, kx * nx, true);
        platz(fn, "out", out, cap_out, ko * nx);
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_wd_tariff_check(par, npar, x, nx, mode, out);
}

/* ---- Tagesengine (slk_sim_engine.h, flache Eingabe struct Input) ----
 * Ablauf in Julia (julia/src/sim_engine.jl): h = simlev_c_engine_new(); simlev_c_engine_run(h, ...) rechnet und
 * schreibt die Report-Vektoren (Zeiger reports, 5 je Asset: worth, money, flows, total, share) an Ort und Stelle;
 * simlev_c_engine_counts und _lots/_sells/_taxes/_prices/_events/_rows holen die uebrigen Ergebnisse;
 * simlev_c_engine_free(h) (simlev_c_engine_new und _free in core/cabi_sim.cpp). Eingaben und Rueckgabe wie dort
 * beschrieben. Laengen hinter dem Feld: je Zeigerfeld (prices, sig_buy, sig_sell, event_w, base_rates, reports) die
 * Zahl der Zeiger (np_*) und die gemeinsame Laenge der Felder hinter den Zeigern, die nicht nullptr sind (n_*, bei
 * reports Platz cap_reports; ohne solche 0, verschiedene Laengen -1); n_ai, n_ad, n_ci, n_cd, n_fees, n_tot0, n_pi,
 * n_pd, n_start, n_filled, n_event, n_d_dcode, n_b_dcode (nullptr: 0), cap_flags_out (mindestens n). Geprueft im
 * Kern (sl_sim_pruef_engine, core/slc_sim_eingang.h), Handle und flags_out hier; Fehler Code 5. */
SIMLEV_C_EXPORT int simlev_c_engine_run(void* h, int64_t n, int64_t na, const double* day, const double* const* prices,
                                        int64_t np_prices, int64_t n_prices, const double* const* sig_buy,
                                        int64_t np_sig_buy, int64_t n_sig_buy, const double* const* sig_sell,
                                        int64_t np_sig_sell, int64_t n_sig_sell, const double* const* event_w,
                                        int64_t np_event_w, int64_t n_event_w, const double* const* base_rates,
                                        int64_t np_base_rates, int64_t n_base_rates, const int32_t* ai, int64_t n_ai,
                                        const double* ad, int64_t n_ad, const int32_t* ci, int64_t n_ci,
                                        const double* cd, int64_t n_cd, const double* fees, int64_t n_fees,
                                        const double* tot0, int64_t n_tot0, const double* tariff_par,
                                        int64_t n_tariff_par, const double* zve, int64_t n_zve, double* const* reports,
                                        int64_t np_reports, int64_t cap_reports, const int32_t* pi, int64_t n_pi,
                                        const double* pd, int64_t n_pd, const double* start, int64_t n_start,
                                        const int32_t* filled, int64_t n_filled, const int32_t* event, int64_t n_event,
                                        int64_t d_nd, const double* d_days, const int32_t* d_dcode, int64_t n_d_dcode,
                                        int64_t b_nd, const double* b_days, const int32_t* b_dcode, int64_t n_b_dcode,
                                        int32_t* flags_out, int64_t cap_flags_out) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_engine_run";
        handle(h, fn, "h");
        platz(fn, "flags_out", flags_out, cap_flags_out, n > 0 ? n : 0);
        const sl_sim_engine_ein e =
            engine_ein(n, na, prices, np_prices, n_prices, sig_buy, np_sig_buy, n_sig_buy, sig_sell, np_sig_sell,
                       n_sig_sell, event_w, np_event_w, n_event_w, base_rates, np_base_rates, n_base_rates, ai, n_ai,
                       ad, n_ad, ci, n_ci, cd, n_cd, fees, n_fees, tot0, n_tot0, tariff_par, n_tariff_par, zve, n_zve,
                       reports, np_reports, cap_reports, pi, n_pi, pd, n_pd, start, n_start, filled, n_filled, event,
                       n_event, d_nd, d_days, d_dcode, n_d_dcode, b_nd, b_days, b_dcode, n_b_dcode);
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_engine(&cx, "setup_prepared", &e));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_engine_run(h, n, na, day, prices, sig_buy, sig_sell, event_w, base_rates, ai, ad, ci, cd, fees,
                               tot0, tariff_par, n_tariff_par, zve, n_zve, reports, pi, pd, start, filled, event, d_nd,
                               d_days, d_dcode, b_nd, b_days, b_dcode, flags_out);
}

/* Vorbereiteter Kernlauf (seit 1.6.5; slk_sim_evaluate.h simlev_run::run_prepared; Beschreibung in core/cabi_sim.cpp).
 * Laengen wie simlev_c_engine_run, dazu n_ev_day, n_ev_filled (nullptr: 0), n_sc (mindestens 3), cap_cnt (mindestens
 * 2); geprueft im Kern (sl_sim_pruef_engine, sl_sim_pruef_static) bzw. hier (sc, cnt, Handles). */
SIMLEV_C_EXPORT int simlev_c_run_prepared(void* h, void* he, int64_t n, int64_t na, const double* day,
                                          const double* const* prices, int64_t np_prices, int64_t n_prices,
                                          const double* const* sig_buy, int64_t np_sig_buy, int64_t n_sig_buy,
                                          const double* const* sig_sell, int64_t np_sig_sell, int64_t n_sig_sell,
                                          const double* const* event_w, int64_t np_event_w, int64_t n_event_w,
                                          const double* const* base_rates, int64_t np_base_rates, int64_t n_base_rates,
                                          const int32_t* ai, int64_t n_ai, const double* ad, int64_t n_ad,
                                          const int32_t* ci, int64_t n_ci, const double* cd, int64_t n_cd,
                                          const double* fees, int64_t n_fees, const double* tot0, int64_t n_tot0,
                                          const double* tariff_par, int64_t n_tariff_par, const double* zve,
                                          int64_t n_zve, double* const* reports, int64_t np_reports,
                                          int64_t cap_reports, const int32_t* pi, int64_t n_pi, const double* pd,
                                          int64_t n_pd, const double* start, int64_t n_start, const int32_t* filled,
                                          int64_t n_filled, const int32_t* event, int64_t n_event, int64_t d_nd,
                                          const double* d_days, const int32_t* d_dcode, int64_t n_d_dcode, int64_t b_nd,
                                          const double* b_days, const int32_t* b_dcode, int64_t n_b_dcode,
                                          int32_t* flags_out, int64_t cap_flags_out, const double* ev_day,
                                          int64_t n_ev_day, const int32_t* ev_filled, int64_t n_ev_filled,
                                          const double* sc, int64_t n_sc, const double* rf, int64_t n_rf, int32_t rf_ok,
                                          int64_t* cnt, int64_t cap_cnt) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_run_prepared";
        handle(h, fn, "h");
        handle(he, fn, "he");
        platz(fn, "flags_out", flags_out, cap_flags_out, n > 0 ? n : 0);
        platz(fn, "sc", sc, n_sc, 3);
        platz(fn, "cnt", cnt, cap_cnt, 2);
        const sl_sim_engine_ein e =
            engine_ein(n, na, prices, np_prices, n_prices, sig_buy, np_sig_buy, n_sig_buy, sig_sell, np_sig_sell,
                       n_sig_sell, event_w, np_event_w, n_event_w, base_rates, np_base_rates, n_base_rates, ai, n_ai,
                       ad, n_ad, ci, n_ci, cd, n_cd, fees, n_fees, tot0, n_tot0, tariff_par, n_tariff_par, zve, n_zve,
                       reports, np_reports, cap_reports, pi, n_pi, pd, n_pd, start, n_start, filled, n_filled, event,
                       n_event, d_nd, d_days, d_dcode, n_d_dcode, b_nd, b_days, b_dcode, n_b_dcode);
        const sl_sim_static_ein s = {feld(ev_day, n_ev_day), feld(ev_filled, n_ev_filled), feld(rf, n_rf)};
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_engine(&cx, "run_prepared", &e));
        kern(cx, sl_sim_pruef_static(&cx, "run_prepared", n, &s));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_run_prepared(h, he, n, na, day, prices, sig_buy, sig_sell, event_w, base_rates, ai, ad, ci, cd,
                                 fees, tot0, tariff_par, n_tariff_par, zve, n_zve, reports, pi, pd, start, filled,
                                 event, d_nd, d_days, d_dcode, b_nd, b_days, b_dcode, flags_out, ev_day, ev_filled, sc,
                                 rf, n_rf, rf_ok, cnt);
}

/* calculate_dates_flags() ueber den Kern (slk_sim_prepare.h, dates_flags): dates n Werte, si[SI_N] (on, years,
 * quarter, end, skip, has_days, step; n_si), start, days (nd Werte, nullptr ohne days), dcode (n_dcode = nd bzw. 0
 * ohne dcode; geprueft im Kern, sl_sim_pruef_sched), out[n] 0/1 (cap_out mindestens n) */
SIMLEV_C_EXPORT int simlev_c_dates_flags(int64_t n, const double* dates, const int32_t* si, int64_t n_si, double start,
                                         int64_t nd, const double* days, const int32_t* dcode, int64_t n_dcode,
                                         int32_t liquidate, int32_t* out, int64_t cap_out) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_dates_flags";
        if (n < 0) len(fn, "dates", n, 0);
        ein(fn, "dates", dates, n, n, true);
        platz(fn, "out", out, cap_out, n);
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_sched(&cx, n_si, si, nd, days != nullptr, n_dcode, dcode != nullptr));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_dates_flags(n, dates, si, start, nd, days, dcode, liquidate, out);
}

/* status[8 na], totals[TT_N]; je Asset nlots, nsells, ntaxes, px_changed; cnt[5]; scal[2]; *err_code, *err_d0
 * (Beschreibung in core/cabi_sim.cpp). Platz hinter jedem Feld (cap_*); h nicht NULL und mit dem Ergebnis eines
 * Laufs, sonst Code 5. */
SIMLEV_C_EXPORT int simlev_c_engine_counts(void* h, double* status, int64_t cap_status, double* totals,
                                           int64_t cap_totals, int64_t* nlots, int64_t cap_nlots, int64_t* nsells,
                                           int64_t cap_nsells, int64_t* ntaxes, int64_t cap_ntaxes, int32_t* px_changed,
                                           int64_t cap_px_changed, int64_t* cnt, int64_t cap_cnt, double* scal,
                                           int64_t cap_scal, int32_t* err_code, double* err_d0) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_engine_counts";
        const int64_t na = ergebnis(h, fn);
        platz(fn, "status", status, cap_status, lage(L_STATUS) * na);
        platz(fn, "totals", totals, cap_totals, lage(L_TT_N));
        platz(fn, "nlots", nlots, cap_nlots, na);
        platz(fn, "nsells", nsells, cap_nsells, na);
        platz(fn, "ntaxes", ntaxes, cap_ntaxes, na);
        platz(fn, "px_changed", px_changed, cap_px_changed, na);
        platz(fn, "cnt", cnt, cap_cnt, 5);
        platz(fn, "scal", scal, cap_scal, 2);
        platz(fn, "err_code", err_code, err_code != nullptr ? 1 : 0, 1);
        platz(fn, "err_d0", err_d0, err_d0 != nullptr ? 1 : 0, 1);
    });
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_counts(h, status, totals, nlots, nsells, ntaxes, px_changed, cnt, scal, err_code, err_d0);
    return SIMLEV_C_OK;
}

namespace {
/* Ergebnis je Anlage a: art 1 Lots, 2 Verkaeufe, 3 Steuerbuchungen (je Eintrag die Werte von lots_out, sells_out,
 * taxes_out), 4 Kursreihe (ihre Laenge) */
int anlage(void* h, int art, int64_t a, const double* out, int64_t cap_out) {
    static const char* const fns[5] = {"", "simlev_c_engine_lots", "simlev_c_engine_sells", "simlev_c_engine_taxes",
                                       "simlev_c_engine_prices"};
    return cabi::run([&] {
        const char* fn = fns[art];
        index(fn, a, ergebnis(h, fn));
        const int64_t je = art == 1 ? lage(L_LOTS) : art == 2 ? lage(L_SELLS) : art == 3 ? lage(L_TAXES) : 1;
        platz(fn, "out", out, cap_out, je * cabi_sim_engine_groesse(h, art, a));
    });
}
}  // namespace

/* Lots von Asset a (0-basiert, 0 <= a < na): je Lot date, count, price, remaining, original, vp, has_vp
 * (cap_out mindestens 7 nlots[a]) */
SIMLEV_C_EXPORT int simlev_c_engine_lots(void* h, int64_t a, double* out, int64_t cap_out) {
    const int rc = anlage(h, 1, a, out, cap_out);
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_lots(h, a, out);
    return SIMLEV_C_OK;
}
/* Verkaeufe von Asset a: je Verkauf date, count, price, gain, taxes, regime, exempt, has_exempt (cap_out mindestens
 * 8 nsells[a]) */
SIMLEV_C_EXPORT int simlev_c_engine_sells(void* h, int64_t a, double* out, int64_t cap_out) {
    const int rc = anlage(h, 2, a, out, cap_out);
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_sells(h, a, out);
    return SIMLEV_C_OK;
}
/* Steuerbuchungen von Asset a: je Eintrag kind, event_date, assessment_date, gross, bonus, taxable, spb_used, paid
 * (cap_out mindestens 8 ntaxes[a]) */
SIMLEV_C_EXPORT int simlev_c_engine_taxes(void* h, int64_t a, double* out, int64_t cap_out) {
    const int rc = anlage(h, 3, a, out, cap_out);
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_taxes(h, a, out);
    return SIMLEV_C_OK;
}
/* Kursreihe von Asset a (n Werte; nach Splits umgerechnet; ohne Split 0 Werte, px_changed[a] = 0; cap_out mindestens
 * so viele) */
SIMLEV_C_EXPORT int simlev_c_engine_prices(void* h, int64_t a, double* out, int64_t cap_out) {
    const int rc = anlage(h, 4, a, out, cap_out);
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_prices(h, a, out);
    return SIMLEV_C_OK;
}
/* Ereignisse: ints[9 k] code, site, day, asset (0-basiert, -1 ohne), aux, y_off, ny, v_off, nv; dbls[2 k] d0, d1;
 * years[cnt[1]] Ganzzahlen (Jahre der Bezeichnungen, Assets); vals[cnt[4]] Werte der details-Ereignisse; Platz hinter
 * jedem Feld */
SIMLEV_C_EXPORT int simlev_c_engine_events(void* h, int32_t* ints, int64_t cap_ints, double* dbls, int64_t cap_dbls,
                                           int32_t* years, int64_t cap_years, double* vals, int64_t cap_vals) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_engine_events";
        ergebnis(h, fn);
        const int64_t k = cabi_sim_engine_groesse(h, 5, 0);
        platz(fn, "ints", ints, cap_ints, lage(L_EV_INTS) * k);
        platz(fn, "dbls", dbls, cap_dbls, lage(L_EV_DBLS) * k);
        platz(fn, "years", years, cap_years, cabi_sim_engine_groesse(h, 6, 0));
        platz(fn, "vals", vals, cap_vals, cabi_sim_engine_groesse(h, 7, 0));
    });
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_events(h, ints, dbls, years, vals);
    return SIMLEV_C_OK;
}
/* Jahreszeilen des Tarifwegs (TR_N je Zeile; cap_rows mindestens TR_N cnt[2]) und KiSt-Salden (Jahr, Betrag;
 * cap_ks mindestens 2 cnt[3]) */
SIMLEV_C_EXPORT int simlev_c_engine_rows(void* h, double* rows, int64_t cap_rows, double* ks, int64_t cap_ks) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_engine_rows";
        ergebnis(h, fn);
        platz(fn, "rows", rows, cap_rows, lage(L_TR_N) * cabi_sim_engine_groesse(h, 8, 0));
        platz(fn, "ks", ks, cap_ks, 2 * cabi_sim_engine_groesse(h, 9, 0));
    });
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_engine_rows(h, rows, ks);
    return SIMLEV_C_OK;
}

/* ── Auswertung von simulation() (slk_sim_evaluate.h; Julia: src/sim_evaluate.jl; Beschreibung in core/cabi_sim.cpp,
 * simlev_c_eval_new und _free dort) ── Laengen hinter dem Feld: je Zeigerfeld Zahl der Zeiger (np_*) und gemeinsame
 * Laenge (n_*; verschiedene Laengen -1), n_day, n_filled (nullptr: 0), n_sc (mindestens 4), n_status_money,
 * n_n_buys, n_n_sells (na), cap_cnt (mindestens 2); geprueft im Kern (sl_sim_pruef_eval) bzw. hier (sc, cnt,
 * Handle). */
SIMLEV_C_EXPORT int simlev_c_eval_run(void* h, int64_t n, int64_t na, const double* const* total, int64_t np_total,
                                      int64_t n_total, const double* const* flows, int64_t np_flows, int64_t n_flows,
                                      const double* const* worth, int64_t np_worth, int64_t n_worth,
                                      const double* const* money, int64_t np_money, int64_t n_money,
                                      const double* const* price, int64_t np_price, int64_t n_price,
                                      const double* day, int64_t n_day, const int32_t* filled, int64_t n_filled,
                                      const double* sc, int64_t n_sc, const double* status_money,
                                      int64_t n_status_money, const double* n_buys, int64_t n_n_buys,
                                      const double* n_sells, int64_t n_n_sells, const double* rf, int64_t n_rf,
                                      int32_t rf_ok, int64_t* cnt, int64_t cap_cnt) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_eval_run";
        handle(h, fn, "h");
        platz(fn, "sc", sc, n_sc, 4);
        platz(fn, "cnt", cnt, cap_cnt, 2);
        sl_sim_eval_ein e;
        e.n = n; e.na = na;
        e.total = zeiger(total, np_total, n_total, na); e.flows = zeiger(flows, np_flows, n_flows, na);
        e.worth = zeiger(worth, np_worth, n_worth, na); e.money = zeiger(money, np_money, n_money, na);
        e.price = zeiger(price, np_price, n_price, na);
        e.day = feld(day, n_day); e.filled = feld(filled, n_filled);
        e.status_money = feld(status_money, n_status_money);
        e.n_buys = feld(n_buys, n_n_buys); e.n_sells = feld(n_sells, n_n_sells); e.rf = feld(rf, n_rf);
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_eval(&cx, &e));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_eval_run(h, n, na, total, flows, worth, money, price, day, filled, sc, status_money, n_buys,
                             n_sells, rf, n_rf, rf_ok, cnt);
}
/* tw, twr, inv, dd [n]; scal[3]; ints[2]; stats[20]; buys, sells [na]; why_i[4], why_v[6]; um_i[3 k]; um_v[3 k];
 * msg_c[m], msg_v[4 m]; *err_phase (Beschreibung in core/cabi_sim.cpp). Platz hinter jedem Feld (cap_*); h nicht
 * NULL, sonst Code 5. */
SIMLEV_C_EXPORT int simlev_c_eval_get(void* h, double* tw, int64_t cap_tw, double* twr, int64_t cap_twr, double* inv,
                                      int64_t cap_inv, double* dd, int64_t cap_dd, double* scal, int64_t cap_scal,
                                      int32_t* ints, int64_t cap_ints, double* stats, int64_t cap_stats,
                                      double* buys, int64_t cap_buys, double* sells, int64_t cap_sells,
                                      int32_t* why_i, int64_t cap_why_i, double* why_v, int64_t cap_why_v,
                                      int32_t* um_i, int64_t cap_um_i, double* um_v, int64_t cap_um_v,
                                      int32_t* msg_c, int64_t cap_msg_c, double* msg_v, int64_t cap_msg_v,
                                      int32_t* err_phase) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_eval_get";
        handle(h, fn, "h");
        const int64_t k = cabi_sim_eval_groesse(h, 6), m = cabi_sim_eval_groesse(h, 7);
        platz(fn, "tw", tw, cap_tw, cabi_sim_eval_groesse(h, 0));
        platz(fn, "twr", twr, cap_twr, cabi_sim_eval_groesse(h, 1));
        platz(fn, "inv", inv, cap_inv, cabi_sim_eval_groesse(h, 2));
        platz(fn, "dd", dd, cap_dd, cabi_sim_eval_groesse(h, 3));
        platz(fn, "scal", scal, cap_scal, 3);
        platz(fn, "ints", ints, cap_ints, 2);
        platz(fn, "stats", stats, cap_stats, lage(L_ST_N));
        platz(fn, "buys", buys, cap_buys, cabi_sim_eval_groesse(h, 4));
        platz(fn, "sells", sells, cap_sells, cabi_sim_eval_groesse(h, 5));
        platz(fn, "why_i", why_i, cap_why_i, 4);
        platz(fn, "why_v", why_v, cap_why_v, 6);
        platz(fn, "um_i", um_i, cap_um_i, 3 * k);
        platz(fn, "um_v", um_v, cap_um_v, 3 * k);
        platz(fn, "msg_c", msg_c, cap_msg_c, m);
        platz(fn, "msg_v", msg_v, cap_msg_v, 4 * m);
        platz(fn, "err_phase", err_phase, err_phase != nullptr ? 1 : 0, 1);
    });
    if (rc != SIMLEV_C_OK) return rc;
    cabi_sim_eval_get(h, tw, twr, inv, dd, scal, ints, stats, buys, sells, why_i, why_v, um_i, um_v, msg_c, msg_v,
                      err_phase);
    return SIMLEV_C_OK;
}

/* xirr (.xirr_rate): t n Werte, amount n_amount Werte (geprueft im Kern, sl_sim_pruef_xirr); *value; Warnungen von
 * uniroot als Codes in wcodes (hoechstens cap, *nw ihre Zahl) */
SIMLEV_C_EXPORT int simlev_c_xirr(int64_t n, const double* t, const double* amount, int64_t n_amount, double end_value,
                                  double horizon, double* value, int32_t* wcodes, int64_t cap, int64_t* nw) {
    const int rc = cabi::run([&] {
        const char* fn = "simlev_c_xirr";
        platz(fn, "value", value, value != nullptr ? 1 : 0, 1);
        platz(fn, "nw", nw, nw != nullptr ? 1 : 0, 1);
        if (cap < 0 || (wcodes == nullptr && cap > 0)) len(fn, "wcodes", cap, 0);
        sl_ctx cx;
        sl_ctx_init(&cx);
        kern(cx, sl_sim_pruef_xirr(&cx, n, t != nullptr, n_amount, amount != nullptr));
    });
    if (rc != SIMLEV_C_OK) return rc;
    return cabi_sim_xirr(n, t, amount, end_value, horizon, value, wcodes, cap, nw);
}

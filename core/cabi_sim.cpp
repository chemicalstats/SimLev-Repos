/* core/cabi_sim.cpp – Rechnung der C-ABI-Hülle der Julia-Bindung, Bereich SIM (Rahmen core/cabi_iho.h): die Rümpfe der
 * Exporte simlev_c_* als innere Funktionen cabi_sim_* ohne Prüfung der Eingaben (Deklarationen und Grund der Teilung
 * in core/cabi_sim.h); die Exporte mit den Prüfungen stehen in core/cabi_sim_eingang.cpp. Die Beschreibungen unten
 * nennen die Exporte. */
#include "cabi_iho.h"
#include "cabi_sim.h"
#include "slk_sim_wrapper.h"     /* NAV von wrapper_nav() (seit 1.5.1) */
#include "slk_sim_evaluate.h" /* Auswertung von simulation(), xirr */

/* NAV eines Fonds-Wrappers (seit 1.5.1; slk_sim_wrapper.h, wrapper_nav_core): G, day, yr (je n), fee, pf, S, d0
 * -> nav, gross, fee_t, acc, paid, hwm (je n); *bad = -1 oder erster Tag (0-basiert) ohne Anteilswert */
int cabi_sim_wrapper_nav(int64_t n, const double* G, const double* day, const int64_t* yr, double fee,
                         double pf, double S, double d0, double* nav, double* gross, double* fee_t,
                         double* acc, double* paid, double* hwm, int64_t* bad) {
    return cabi::run([&] {
        if (n < 0) cabi::badcall("wrapper_nav: Abmessungen passen nicht");
        *bad = simlev::wrapper_nav_core(n, G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm);
    });
}

int cabi_sim_wd_tariff_check(const double* par, int64_t npar, const double* x, int64_t nx, int64_t mode,
                             double* out) {
    return cabi::run([&] {
        simlev::TariffCore TC;
        std::vector<double> p(par, par + (npar > 0 ? npar : 0));
        if (!TC.init(p) || !TC.on) cabi::badcall("Tarifparameter: falsche L\u00e4nge");
        if (nx < 0 || mode < 1 || mode > 6) cabi::badcall("wd_tariff_check: Abmessungen passen nicht");
        if (mode == 3) {
            double row[simlev::TR_N];
            for (int64_t i = 0; i < nx; i++) {
                double ks = 0.0;
                const double D = TC.close(x[i], x[i + nx], x[i + 2 * nx], x[i + 3 * nx], x[i + 4 * nx], SIMLEV_NA, row, ks);
                row[simlev::TR_YEAR] = SIMLEV_NA;
                for (int c = 0; c < (int) simlev::TR_N; c++) out[i + nx * c] = std::isnan(D) ? SIMLEV_NA : row[c];
            }
        } else if (mode == 6) {
            for (int64_t i = 0; i < nx; i++) {
                const double e = TC.income_tax(x[i]);
                out[i] = e; out[i + nx] = TC.soli(e); out[i + 2 * nx] = x[i] > 0 ? e / x[i] * 100 : SIMLEV_NA;
                out[i + 3 * nx] = TC.marginal(x[i]);
            }
        } else {
            for (int64_t i = 0; i < nx; i++)
                out[i] = mode == 1 ? TC.income_tax(x[i]) : mode == 2 ? TC.soli(x[i]) : mode == 4 ? TC.x_of(x[i])
                                                                                            : TC.marginal(x[i]);
        }
    });
}

/* ---- Tagesengine (slk_sim_engine.h, flache Eingabe struct Input) ----
 * Ablauf in Julia (julia/src/sim_engine.jl): h = simlev_c_engine_new(); simlev_c_engine_run(h, ...) rechnet und
 * schreibt die Report-Vektoren (Zeiger reports, 5 je Asset: worth, money, flows, total, share) an Ort und Stelle;
 * simlev_c_engine_counts und _lots/_sells/_taxes/_prices/_events/_rows holen die uebrigen Ergebnisse;
 * simlev_c_engine_free(h). Das Engine-Objekt gehoert dem Aufrufer (kein globaler Zustand; je Thread eigene
 * Objekte). Eingaben wie python/src/_ext_sim.cpp (sim_engine_run): ai[AI_N na], ad[AD_N na], ci[CI_N],
 * cd[CD_N], fees[15] (seit 1.6.5 mit Depotgebuehr), tot0[TT_N], tariff_par[n_tariff_par], zve[2 n_zve] (Jahr, zvE);
 * event_w und base_rates:
 * nullptr oder je Asset ein Zeiger (nullptr ohne Spalte). Der Kern rechnet vorher die
 * Vorbereitung (slk_sim_prepare.h): pi[PI_N], pd[PD_N], start[na], filled[n] bzw. nullptr, event[n] bzw.
 * nullptr, Tage der Plaene (d_*, b_*); flags_out[n] erhaelt die Tagesflags (Freibetragstage fuer das Ergebnis).
 * Rueckgabe von simlev_c_engine_run: 0 in Ordnung, 6 Abbruch (NA in einer Bedingung bzw. Split-Verhaeltnis;
 * Angaben ueber simlev_c_engine_counts), sonst wie die uebrigen Exporte. */
SIMLEV_C_EXPORT void* simlev_c_engine_new(void) { return new (std::nothrow) simlev_engine::Engine(); }
SIMLEV_C_EXPORT void simlev_c_engine_free(void* h) { delete static_cast<simlev_engine::Engine*>(h); }

int cabi_sim_engine_run(void* h, int64_t n, int64_t na, const double* day,
                        const double* const* prices, const double* const* sig_buy,
                        const double* const* sig_sell, const double* const* event_w,
                        const double* const* base_rates, const int32_t* ai, const double* ad,
                        const int32_t* ci, const double* cd, const double* fees,
                        const double* tot0, const double* tariff_par, int64_t n_tariff_par,
                        const double* zve, int64_t n_zve, double* const* reports,
                        const int32_t* pi, const double* pd, const double* start, const int32_t* filled,
                        const int32_t* event, int64_t d_nd, const double* d_days,
                        const int32_t* d_dcode, int64_t b_nd, const double* b_days,
                        const int32_t* b_dcode, int32_t* flags_out) {
    int rcode = 0;
    const int rc = cabi::run([&] {
        simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
        simlev_engine::Input I;
        I.n = n; I.na = na; I.day = day;
        I.price = prices; I.sig_buy = sig_buy; I.sig_sell = sig_sell; I.event_w = event_w; I.base_rates = base_rates;
        I.ai = ai; I.ad = ad; I.ci = ci; I.cd = cd; I.fees = fees; I.tot0 = tot0;
        I.tariff_par = tariff_par; I.n_tariff_par = n_tariff_par; I.zve = zve; I.n_zve = n_zve; I.reports = reports;
        simlev_prepare::PrepFlat F;
        F.pi = pi; F.pd = pd; F.start = start; F.filled = filled; F.event = event;
        F.d_nd = d_nd; F.d_days = d_days; F.d_dcode = d_dcode; F.b_nd = b_nd; F.b_days = b_days; F.b_dcode = b_dcode;
        const int bad = E.setup_prepared(I, F);
        if (bad) cabi::badcall("simlev_c_engine_run: Eingabe passt nicht (%d).", bad);
        for (int64_t i = 0; i < n; i++) flags_out[i] = E.prep_flags[(std::size_t) i];
        rcode = E.run();
    });
    if (rc != SIMLEV_C_OK) return rc;
    return rcode != 0 ? 6 : SIMLEV_C_OK;
}

/* Vorbereiteter Kernlauf (seit 1.6.5; slk_sim_evaluate.h simlev_run::run_prepared):
 * Tagesengine und Auswertung in einem Aufruf (Julia: src/sim_prepared.jl). h aus simlev_c_engine_new, he aus
 * simlev_c_eval_new; Eingaben der Engine wie simlev_c_engine_run, dazu die Teile der Auswertung ohne den Lauf: day (n),
 * filled nullptr oder n Werte 0/1, sc[3] start_date, stopp_date, start_value; rf nullptr oder n_rf Werte, rf_ok.
 * Die Ergebnisse holen simlev_c_engine_* (h) und simlev_c_eval_get (he); cnt[2] wie simlev_c_eval_run. Rueckgabe wie
 * simlev_c_engine_run: 0 in Ordnung (Engine und Auswertung gerechnet), 6 Abbruch der Engine (Auswertung nicht
 * gerechnet), sonst wie die uebrigen Exporte. */
int cabi_sim_run_prepared(void* h, void* he, int64_t n, int64_t na, const double* day,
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
                          const double* rf, int64_t n_rf, int32_t rf_ok, int64_t* cnt) {
    int rcode = 0;
    const int rc = cabi::run([&] {
        simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
        simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(he);
        R = simlev_eval::Result();
        simlev_engine::Input I;
        I.n = n; I.na = na; I.day = day;
        I.price = prices; I.sig_buy = sig_buy; I.sig_sell = sig_sell; I.event_w = event_w; I.base_rates = base_rates;
        I.ai = ai; I.ad = ad; I.ci = ci; I.cd = cd; I.fees = fees; I.tot0 = tot0;
        I.tariff_par = tariff_par; I.n_tariff_par = n_tariff_par; I.zve = zve; I.n_zve = n_zve; I.reports = reports;
        simlev_prepare::PrepFlat F;
        F.pi = pi; F.pd = pd; F.start = start; F.filled = filled; F.event = event;
        F.d_nd = d_nd; F.d_days = d_days; F.d_dcode = d_dcode; F.b_nd = b_nd; F.b_days = b_days; F.b_dcode = b_dcode;
        simlev_run::EvalStatic S;
        S.day = ev_day; S.filled = ev_filled; S.start_date = sc[0]; S.stopp_date = sc[1]; S.start_value = sc[2];
        S.rf = rf; S.n_rf = n_rf; S.rf_ok = rf_ok;
        int bad = 0;
        rcode = simlev_run::run_prepared(E, I, F, S, R, &bad);
        if (rcode == 1) cabi::badcall("simlev_c_run_prepared: Eingabe passt nicht (%d).", bad);
        if (rcode == 3) cabi::badcall("simlev_c_run_prepared: Eingabe der Auswertung passt nicht.");
        for (int64_t i = 0; i < n; i++) flags_out[i] = E.prep_flags[(std::size_t) i];
        cnt[0] = (int64_t) R.um.size();
        cnt[1] = (int64_t) R.msgs.size();
    });
    if (rc != SIMLEV_C_OK) return rc;
    return rcode == 2 ? 6 : SIMLEV_C_OK;
}

/* calculate_dates_flags() ueber den Kern (slk_sim_prepare.h, dates_flags): si[SI_N] (on, years,
 * quarter, end, skip, has_days, step), start, days/dcode (nd Werte, nullptr ohne days), out[n] 0/1 */
int cabi_sim_dates_flags(int64_t n, const double* dates, const int32_t* si, double start, int64_t nd,
                         const double* days, const int32_t* dcode, int32_t liquidate, int32_t* out) {
    return cabi::run([&] {
        simlev_prepare::dates_flags(n, dates, simlev_prepare::sched_of(si, start, nd, days, dcode), liquidate, out);
    });
}

/* status[8 na], totals[TT_N]; je Asset nlots, nsells, ntaxes, px_changed; cnt[5] Ereignisse, Ganzzahlen der
 * Ereignisse (Jahre, Assets), Jahreszeilen, KiSt-Salden, Werte der details-Ereignisse; scal[2] fee_paid, tax_unpaid
 * (seit 1.6.4 ohne refund_due: ohne Leser);
 * *err_code Code, *err_d0 Wert zum Code (ohne Abbruch beide 0; seit 1.6.3 ohne Stelle, Tag, Asset: ohne Leser) */
void cabi_sim_engine_counts(void* h, double* status, double* totals, int64_t* nlots, int64_t* nsells,
                            int64_t* ntaxes, int32_t* px_changed, int64_t* cnt, double* scal,
                            int32_t* err_code, double* err_d0) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.status_out(status);
    E.totals_out(totals);
    for (int k = 0; k < E.na; k++) {
        nlots[k] = (int64_t) E.buys[(std::size_t) k].size();
        nsells[k] = (int64_t) E.sells[(std::size_t) k].size();
        ntaxes[k] = (int64_t) E.taxes[(std::size_t) k].size();
        px_changed[k] = E.px_changed[(std::size_t) k];
    }
    cnt[0] = (int64_t) E.events.size(); cnt[1] = (int64_t) E.ev_ints.size();
    cnt[2] = (int64_t) E.rows.size(); cnt[3] = (int64_t) E.ks.size(); cnt[4] = (int64_t) E.ev_vals.size();
    scal[0] = E.fee_paid; scal[1] = E.tax_unpaid;
    *err_code = E.err.code;   /* seit 1.6.3 ohne site, day, asset (ohne Leser) */
    *err_d0 = E.err.d0;
}

/* Lots von Asset a (0-basiert): je Lot date, count, price, remaining, original, vp, has_vp */
void cabi_sim_engine_lots(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->lots_out((int) a, out);
}
/* Verkaeufe von Asset a: je Verkauf date, count, price, gain, taxes, regime, exempt, has_exempt */
void cabi_sim_engine_sells(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->sells_out((int) a, out);
}
/* Steuerbuchungen von Asset a: je Eintrag kind, event_date, assessment_date, gross, bonus, taxable, spb_used, paid */
void cabi_sim_engine_taxes(void* h, int64_t a, double* out) {
    static_cast<simlev_engine::Engine*>(h)->taxes_out((int) a, out);
}
/* Kursreihe von Asset a (n Werte; nach Splits umgerechnet) */
void cabi_sim_engine_prices(void* h, int64_t a, double* out) {
    const std::vector<double>& x = static_cast<simlev_engine::Engine*>(h)->px[(std::size_t) a];
    for (std::size_t i = 0; i < x.size(); i++) out[i] = x[i];
}
/* Ereignisse: ints[9 k] code, site, day, asset (0-basiert, -1 ohne), aux, y_off, ny, v_off, nv; dbls[2 k] d0, d1;
 * years[cnt[1]] Ganzzahlen (Jahre der Bezeichnungen, Assets); vals[cnt[4]] Werte der details-Ereignisse */
void cabi_sim_engine_events(void* h, int32_t* ints, double* dbls, int32_t* years, double* vals) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.events_out(ints, dbls);
    for (std::size_t j = 0; j < E.ev_ints.size(); j++) years[j] = E.ev_ints[j];
    for (std::size_t j = 0; j < E.ev_vals.size(); j++) vals[j] = E.ev_vals[j];
}
/* Jahreszeilen des Tarifwegs (TR_N je Zeile) und KiSt-Salden (Jahr, Betrag) */
void cabi_sim_engine_rows(void* h, double* rows, double* ks) {
    const simlev_engine::Engine& E = *static_cast<simlev_engine::Engine*>(h);
    E.rows_out(rows);
    E.ks_out(ks);
}

/* ── Auswertung von simulation() (slk_sim_evaluate.h; Julia: src/sim_evaluate.jl) ─────────────────
 * h = simlev_c_eval_new(); simlev_c_eval_run(h, ...) rechnet; cnt[2] = Zeilen von undefined_metrics, Warnungen;
 * simlev_c_eval_get holt die Ergebnisse; simlev_c_eval_free(h). Eingaben wie python/src/_ext_sim.cpp
 * (sim_evaluate): je Asset Zeiger auf total, flows, worth, money, price (n); filled nullptr oder n Werte 0/1;
 * sc[4] start_date, stopp_date, start_value, tax_unpaid; rf nullptr oder n_rf Werte. Rueckgabe 0 (auch bei einem
 * Abbruch des Kerns, err in simlev_c_eval_get), 5 bei fehlerhafter Eingabe. */
SIMLEV_C_EXPORT void* simlev_c_eval_new(void) { return new (std::nothrow) simlev_eval::Result(); }
SIMLEV_C_EXPORT void simlev_c_eval_free(void* h) { delete static_cast<simlev_eval::Result*>(h); }
int cabi_sim_eval_run(void* h, int64_t n, int64_t na, const double* const* total,
                      const double* const* flows, const double* const* worth,
                      const double* const* money, const double* const* price, const double* day,
                      const int32_t* filled, const double* sc, const double* status_money,
                      const double* n_buys, const double* n_sells, const double* rf, int64_t n_rf,
                      int32_t rf_ok, int64_t* cnt) {
    return cabi::run([&] {
        simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(h);
        R = simlev_eval::Result();
        simlev_eval::In I;
        I.n = n; I.na = na; I.total = total; I.flows = flows; I.worth = worth; I.money = money; I.price = price;
        I.day = day; I.filled = filled;
        I.start_date = sc[0]; I.stopp_date = sc[1]; I.start_value = sc[2]; I.tax_unpaid = sc[3];
        I.status_money = status_money; I.n_buys = n_buys; I.n_sells = n_sells; I.rf = rf; I.n_rf = n_rf; I.rf_ok = rf_ok;
        if (simlev_eval::evaluate(I, R) == 2) cabi::badcall("simlev_c_eval_run: Eingabe passt nicht.");
        cnt[0] = (int64_t) R.um.size();
        cnt[1] = (int64_t) R.msgs.size();
    });
}
/* tw, twr, inv, dd [n]; scal[3] cagr, ttwror, open_tax_debt; ints[2] has_ext_flows, longest_dd;
 * stats[20]; buys, sells [na]; why_i[4], why_v[6] (je cagr/ttwror: gesetzt, detail bzw. v0..v2);
 * um_i[3 k] metric, reason, detail; um_v[3 k]; msg_c[m], msg_v[4 m]; *err_phase (seit 1.6.3 nur die gelesenen Felder,
 * ohne skew_lgl, kurt_lgl, why.reason, err_site) */
void cabi_sim_eval_get(void* h, double* tw, double* twr, double* inv, double* dd, double* scal,
                       int32_t* ints, double* stats, double* buys, double* sells, int32_t* why_i,
                       double* why_v, int32_t* um_i, double* um_v, int32_t* msg_c, double* msg_v,
                       int32_t* err_phase) {
    const simlev_eval::Result& R = *static_cast<simlev_eval::Result*>(h);
    std::copy(R.total_worth.begin(), R.total_worth.end(), tw);
    std::copy(R.twr_index.begin(), R.twr_index.end(), twr);
    std::copy(R.invested.begin(), R.invested.end(), inv);
    std::copy(R.drawdowns.begin(), R.drawdowns.end(), dd);
    scal[0] = R.cagr; scal[1] = R.ttwror; scal[2] = R.open_tax_debt;
    ints[0] = R.has_ext_flows; ints[1] = R.longest_dd;
    std::copy(R.stats, R.stats + simlev_eval::ST_N, stats);
    std::copy(R.buys.begin(), R.buys.end(), buys);
    std::copy(R.sells.begin(), R.sells.end(), sells);
    for (int k = 0; k < 2; k++) {
        why_i[2 * k] = R.why_set[k]; why_i[2 * k + 1] = R.why[k].detail;
        for (int j = 0; j < 3; j++) why_v[3 * k + j] = R.why[k].v[j];
    }
    for (std::size_t i = 0; i < R.um.size(); i++) {
        um_i[3 * i] = R.um[i].metric; um_i[3 * i + 1] = R.um[i].reason; um_i[3 * i + 2] = R.um[i].detail;
        for (int j = 0; j < 3; j++) um_v[3 * i + j] = R.um[i].v[j];
    }
    for (std::size_t i = 0; i < R.msgs.size(); i++) {
        msg_c[i] = R.msgs[i].code;
        for (int j = 0; j < 4; j++) msg_v[4 * i + j] = R.msgs[i].v[j];
    }
    *err_phase = R.err_phase;
}

/* xirr (.xirr_rate): *value; Warnungen von uniroot als Codes in wcodes (hoechstens cap, *nw ihre Zahl) */
int cabi_sim_xirr(int64_t n, const double* t, const double* amount, double end_value, double horizon,
                  double* value, int32_t* wcodes, int64_t cap, int64_t* nw) {
    return cabi::run([&] {
        std::vector<simlev_eval::Msg> m;
        *value = simlev_eval::xirr(n, t, amount, end_value, horizon, &m);
        *nw = (int64_t) m.size();
        for (std::size_t i = 0; i < m.size() && (int64_t) i < cap; i++) wcodes[i] = m[i].code;
    });
}

/* ── Auskunft für die Prüfungen der Exporte (core/cabi_sim.h) ──────────────────────────────────────────────────── *
 * Als selten ausgeführt markiert (cold): GCC rechnet solche Funktionen nicht in das Wachstumsbudget des Inliners für
 * diese Einheit, so bleiben dessen Entscheidungen in den Rechenfunktionen und deren Maschinencode unverändert (ohne
 * die Markierung verschiebt schon diese Auskunft das Inlining in simlev_eval::evaluate). */
#if defined(__GNUC__)
#define CABI_SIM_SELTEN __attribute__((cold))
#else
#define CABI_SIM_SELTEN
#endif
CABI_SIM_SELTEN int64_t cabi_sim_engine_groesse(const void* h, int was, int64_t a) {
    const simlev_engine::Engine& E = *static_cast<const simlev_engine::Engine*>(h);
    const std::size_t na = (std::size_t) (E.na > 0 ? E.na : 0), k = (std::size_t) a;
    switch (was) {
    case 0:
        return E.na < 0 || E.buys.size() != na || E.sells.size() != na || E.taxes.size() != na ||
                       E.px.size() != na || E.px_changed.size() != na
                   ? -1
                   : (int64_t) E.na;
    case 1: return (int64_t) E.buys[k].size();
    case 2: return (int64_t) E.sells[k].size();
    case 3: return (int64_t) E.taxes[k].size();
    case 4: return (int64_t) E.px[k].size();
    case 5: return (int64_t) E.events.size();
    case 6: return (int64_t) E.ev_ints.size();
    case 7: return (int64_t) E.ev_vals.size();
    case 8: return (int64_t) E.rows.size();
    case 9: return (int64_t) E.ks.size();
    default: return -1;
    }
}
CABI_SIM_SELTEN int64_t cabi_sim_eval_groesse(const void* h, int was) {
    const simlev_eval::Result& R = *static_cast<const simlev_eval::Result*>(h);
    switch (was) {
    case 0: return (int64_t) R.total_worth.size();
    case 1: return (int64_t) R.twr_index.size();
    case 2: return (int64_t) R.invested.size();
    case 3: return (int64_t) R.drawdowns.size();
    case 4: return (int64_t) R.buys.size();
    case 5: return (int64_t) R.sells.size();
    case 6: return (int64_t) R.um.size();
    case 7: return (int64_t) R.msgs.size();
    default: return -1;
    }
}

/* Feldlagen der flachen Felder: Julia und die Kerne teilen keine Strukturen, wohl aber feste
 * Groessen und Schrittweiten der flachen Ein- und Ausgaben, die julia/src/sim_engine.jl und sim_evaluate.jl als
 * Zahlen annehmen (_CABI_LAYOUT). Julia vergleicht sie beim Vorkompilieren mit diesen Werten; eine Abweichung
 * (der Kern liest oder schreibt sonst neben die Felder von Julia) bricht mit Namen und Werten ab. Wert k:
 * 0 AI_N, 1 AD_N, 2 CI_N, 3 CD_N, 4 TT_N, 5 PI_N, 6 PD_N, 7 SI_N, 8 TR_N, 9 ST_N, dann die Werte je Eintrag von
 * 10 status_out, 11 lots_out, 12 sells_out, 13 taxes_out und 14, 15 events_out (Ganzzahlen, Zahlen); die
 * letzten sechs stehen dort als Zahlen und sind hier mitzufuehren. Danach -1. Als switch ohne Feld und Schleife:
 * So bleibt der Maschinencode der uebrigen Funktionen der Einheit unveraendert (geprueft; eine Fassung mit
 * lokalem Feld aenderte die Codeerzeugung anderer Funktionen). */
SIMLEV_C_EXPORT int64_t simlev_c_flat_layout(int64_t k) {
    switch (k) {
    case 0: return simlev_engine::AI_N; case 1: return simlev_engine::AD_N; case 2: return simlev_engine::CI_N;
    case 3: return simlev_engine::CD_N; case 4: return simlev_engine::TT_N; case 5: return simlev_prepare::PI_N;
    case 6: return simlev_prepare::PD_N; case 7: return simlev_prepare::SI_N; case 8: return simlev::TR_N;
    case 9: return simlev_eval::ST_N; case 10: return 8; case 11: return 7; case 12: return 8; case 13: return 8;
    case 14: return 9; case 15: return 2; default: return -1;
    }
}

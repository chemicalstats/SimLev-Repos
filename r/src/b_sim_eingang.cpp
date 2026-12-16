/* r/src/b_sim_eingang.cpp -- geprüfte Eingänge der .Call-Hüllen der Tagesengine, ihrer Vorbereitung und Auswertung
 * (Bereich SIM; Registrierung in init.cpp). Jede Hülle hier liest aus ihren Argumenten Länge und Vorhandensein der
 * Felder, die die Rechenfunktionen lesen oder schreiben, lässt sie vom Kern prüfen (core/slc_sim_eingang.h, dieselben
 * Prüfungen wie für Python und Julia) und ruft danach die Hülle mit der Rechnung in b_sim.cpp (b_sim_* bzw.
 * b_wrapper_nav_core, gleiche Argumente); die dort vorhandenen Prüfungen von Typ und Länge bleiben. Getrennt von
 * b_sim.cpp, weil dort jeder zusätzliche Code die Entscheidungen des Inliners in den Rechenfunktionen verschiebt
 * (Grund in core/cabi_sim.h). Typen prüft b_sim.cpp; Felder, deren Werte der Kern liest (pi, si), müssen hier schon
 * ganzzahlig sein. Die Ausgaben der Engine (reports, 5 je Anlage zu n Werten) legt b_sim.cpp selbst an; ihre Längen
 * stehen hier daher so, wie sie dort entstehen. Die Hülle des Auslösers (C_sl_trig_run) steht ganz hier: sie ruft
 * sl_trig_run mit den Längen ihrer Argumente, die der Kern selbst prüft. */

#include <R.h>
#include <Rinternals.h>

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "slc_sim_chk.h"
#include "slc_sim_eingang.h"

extern "C" {

#include "huelle_r.h"   /* Kontext, Rueckmeldungen, Argumentpruefungen */

/* Hüllen mit der Rechnung (b_sim.cpp) */
SEXP b_sim_dates_flags(SEXP inp);
SEXP b_sim_engine_run(SEXP inp);
SEXP b_sim_evaluate(SEXP inp);
SEXP b_sim_xirr(SEXP t, SEXP amount, SEXP end_value, SEXP horizon);
SEXP b_sim_run_prepared(SEXP inp, SEXP ev);
SEXP b_wrapper_nav_core(SEXP s_G, SEXP s_day, SEXP s_yr, SEXP s_fee, SEXP s_pf, SEXP s_S, SEXP s_d0);

/* Element name der Liste inp oder NULL (das Fehlen meldet b_sim.cpp) */
static SEXP el0(SEXP list, const char *name)
{
    SEXP nm = Rf_getAttrib(list, R_NamesSymbol);
    R_xlen_t i, n;
    if (TYPEOF(list) != VECSXP || TYPEOF(nm) != STRSXP) return R_NilValue;
    n = XLENGTH(list);
    for (i = 0; i < n; i++)
        if (strcmp(name, CHAR(STRING_ELT(nm, i))) == 0) return VECTOR_ELT(list, i);
    return R_NilValue;
}

/* Zahl der Tage n (integer oder double, ganzzahlig, |n| <= 2^53) als int64_t; den Bereich prüft der Kern */
static int64_t tage(SEXP x, const char *fn)
{
    double v = NAN;
    if (XLENGTH(x) == 1 && TYPEOF(x) == INTSXP && INTEGER(x)[0] != NA_INTEGER) v = INTEGER(x)[0];
    if (XLENGTH(x) == 1 && TYPEOF(x) == REALSXP) v = REAL(x)[0];
    if (!(v >= -9007199254740992.0 && v <= 9007199254740992.0) || v != (double) (int64_t) v)
        Rf_errorcall(R_NilValue, "interner Fehler: %s: n muss ganzzahlig sein", fn);
    return (int64_t) v;
}

/* Feld: vorhanden (nicht NULL), Zahl der Werte */
static sl_sim_feld feld(SEXP x)
{
    sl_sim_feld f = {!Rf_isNull(x), (int64_t) Rf_xlength(x)};
    return f;
}

/* Liste je Anlage (Elemente NULL: ohne Feld): Zahl, Zahl der Elemente nicht NULL, gemeinsame Länge (verschieden -1) */
static sl_sim_zeiger zeiger(SEXP x)
{
    sl_sim_zeiger z = {!Rf_isNull(x), (int64_t) Rf_xlength(x), 0, 0};
    R_xlen_t a;
    if (TYPEOF(x) != VECSXP) return z;
    for (a = 0; a < XLENGTH(x); a++) {
        SEXP v = VECTOR_ELT(x, a);
        if (Rf_isNull(v)) continue;
        if (z.k == 0) z.n_je = (int64_t) Rf_xlength(v);
        else if (z.n_je != (int64_t) Rf_xlength(v)) z.n_je = -1;
        z.k++;
    }
    return z;
}

/* ganzzahliges Feld, dessen Werte der Kern liest (NULL: fehlt, n = 0) */
static const int32_t *ganz(SEXP x, const char *name, int64_t *n)
{
    *n = (int64_t) Rf_xlength(x);
    if (Rf_isNull(x)) return NULL;
    if (TYPEOF(x) != INTSXP) Rf_errorcall(R_NilValue, "sim_engine_run: Eingabe '%s' passt nicht", name);
    return (const int32_t *) INTEGER(x);
}

/* Tage und Codes eines Plans (wie sched_days in b_sim.cpp: ohne Tage gilt dcode nicht) */
static void plan(SEXP inp, const char *dn, const char *cn, sl_sim_feld *days, sl_sim_feld *dcode)
{
    SEXP d = el0(inp, dn);
    const sl_sim_feld leer = {0, 0};
    *days = feld(d);
    *dcode = Rf_isNull(d) ? leer : feld(el0(inp, cn));
}

/* Eingabe der Tagesengine aus inp (Aufbau wie engine_in in b_sim.cpp) */
static void engine(SEXP inp, const char *fn, int64_t *n_out)
{
    sl_sim_engine_ein e;
    sl_ctx cx;
    SEXP prices = el0(inp, "price"), zv = el0(inp, "zve");
    const int64_t n = tage(el0(inp, "n"), "sim_engine_run"), na = (int64_t) Rf_xlength(prices);
    e.n = n;
    e.na = na;
    e.price = zeiger(prices);
    e.sig_buy = zeiger(el0(inp, "sig_buy"));
    e.sig_sell = zeiger(el0(inp, "sig_sell"));
    e.event_w = zeiger(el0(inp, "event_w"));
    e.base_rates = zeiger(el0(inp, "base_rates"));
    /* reports: b_sim.cpp legt 5 na Vektoren zu n Werten an */
    e.reports.da = 1; e.reports.np = 5 * na; e.reports.k = 5 * na; e.reports.n_je = e.n;
    e.ai = feld(el0(inp, "ai")); e.ad = feld(el0(inp, "ad")); e.ci = feld(el0(inp, "ci")); e.cd = feld(el0(inp, "cd"));
    e.fees = feld(el0(inp, "fees")); e.tot0 = feld(el0(inp, "tot0"));
    e.tariff_par = feld(el0(inp, "tariff_par"));
    e.zve = feld(zv); e.zve.n = (int64_t) Rf_xlength(zv) / 2;   /* Paare wie I.n_zve */
    e.pi = ganz(el0(inp, "pi"), "pi", &e.n_pi);
    e.pd = feld(el0(inp, "pd")); e.start = feld(el0(inp, "start"));
    e.filled = feld(el0(inp, "filled")); e.event = feld(el0(inp, "event"));
    plan(inp, "d_days", "d_dcode", &e.d_days, &e.d_dcode);
    plan(inp, "b_days", "b_dcode", &e.b_days, &e.b_dcode);
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_engine(&cx, fn, &e), 0);
    if (n_out) *n_out = e.n;
}

/* calculate_dates_flags() (R/sim_base.R) ueber den Kern: inp = list(dates, si, start, days, dcode, liquidate) */
SEXP C_sim_dates_flags(SEXP inp)
{
    sl_ctx cx;
    sl_sim_feld days, dcode;
    int64_t n_si;
    const int32_t *si = ganz(el0(inp, "si"), "si", &n_si);
    plan(inp, "days", "dcode", &days, &dcode);
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_sched(&cx, n_si, si, days.n, days.da, dcode.n, dcode.da), 0);
    return b_sim_dates_flags(inp);
}

/* Tagesengine: inp wie b_sim_engine_run */
SEXP C_sim_engine_run(SEXP inp)
{
    engine(inp, "setup_prepared", NULL);
    return b_sim_engine_run(inp);
}

/* Auswertung von simulation(): inp wie b_sim_evaluate */
SEXP C_sim_evaluate(SEXP inp)
{
    sl_sim_eval_ein e;
    sl_ctx cx;
    SEXP total = el0(inp, "total");
    e.n = tage(el0(inp, "n"), "sim_evaluate");
    e.na = (int64_t) Rf_xlength(total);
    e.total = zeiger(total);
    e.flows = zeiger(el0(inp, "flows"));
    e.worth = zeiger(el0(inp, "worth"));
    e.money = zeiger(el0(inp, "money"));
    e.price = zeiger(el0(inp, "price"));
    e.day = feld(el0(inp, "day")); e.filled = feld(el0(inp, "filled"));
    e.status_money = feld(el0(inp, "status_money"));
    e.n_buys = feld(el0(inp, "n_buys")); e.n_sells = feld(el0(inp, "n_sells"));
    e.rf = feld(el0(inp, "rf"));
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_eval(&cx, &e), 0);
    return b_sim_evaluate(inp);
}

/* .xirr_rate(t, amount, end_value, horizon) ueber den Kern */
SEXP C_sim_xirr(SEXP t, SEXP amount, SEXP end_value, SEXP horizon)
{
    sl_ctx cx;
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_xirr(&cx, (int64_t) Rf_xlength(t), !Rf_isNull(t), (int64_t) Rf_xlength(amount),
                                  !Rf_isNull(amount)), 0);
    return b_sim_xirr(t, amount, end_value, horizon);
}

/* Vorbereiteter Kernlauf: inp wie C_sim_engine_run, ev wie b_sim_run_prepared */
SEXP C_sim_run_prepared(SEXP inp, SEXP ev)
{
    sl_sim_static_ein s;
    sl_ctx cx;
    int64_t n;
    engine(inp, "run_prepared", &n);
    s.day = feld(el0(ev, "day"));
    s.filled = feld(el0(ev, "filled"));
    s.rf = feld(el0(ev, "rf"));
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_static(&cx, "run_prepared", n, &s), 0);
    return b_sim_run_prepared(inp, ev);
}

/* NAV eines Fonds-Wrappers: G, day, yr je n Werte (n Länge von G), fee, pf, S, d0 wie b_wrapper_nav_core */
SEXP C_wrapper_nav_core(SEXP s_G, SEXP s_day, SEXP s_yr, SEXP s_fee, SEXP s_pf, SEXP s_S, SEXP s_d0)
{
    sl_ctx cx;
    ctx_init(&cx);
    finish(&cx, sl_sim_pruef_wrapper_nav(&cx, (int64_t) Rf_xlength(s_G), (int64_t) Rf_xlength(s_day),
                                         (int64_t) Rf_xlength(s_yr)), 0);
    return b_wrapper_nav_core(s_G, s_day, s_yr, s_fee, s_pf, s_S, s_d0);
}

static void bad(const char *what) { Rf_errorcall(R_NilValue, "interner Fehler: %s", what); }

/* Maske (logisch oder ganzzahlig, Laenge n) oder NULL */
static const int *maske(SEXP h, R_xlen_t n, const char *what)
{
    if (h == R_NilValue) return NULL;
    if ((TYPEOF(h) != LGLSXP && TYPEOF(h) != INTSXP) || XLENGTH(h) != n) bad(what);
    return TYPEOF(h) == LGLSXP ? LOGICAL(h) : INTEGER(h);
}

/* Ausloeser -> logischer Vektor (n); V (n x nleaf), abs, thr, grp, handel und der Puffer t (n) mit ihren tatsächlichen
 * Längen an den Kern */
SEXP C_sl_trig_run(SEXP V, SEXP abs_, SEXP thr, SEXP grp, SEXP modus, SEXP regel, SEXP handel)
{
    sl_ctx cx;
    SEXP d = Rf_getAttrib(V, R_DimSymbol), out;
    R_xlen_t n, L, i;
    unsigned char *a, *t;
    int st;
    if (TYPEOF(V) != REALSXP || TYPEOF(d) != INTSXP || XLENGTH(d) != 2) bad("trig_run: V");
    n = INTEGER(d)[0]; L = INTEGER(d)[1];
    if (TYPEOF(abs_) != LGLSXP || XLENGTH(abs_) != L || TYPEOF(thr) != REALSXP || XLENGTH(thr) != L ||
        TYPEOF(grp) != INTSXP || XLENGTH(grp) != L) bad("trig_run: Teile");
    a = (unsigned char *) R_alloc((size_t) (L > 0 ? L : 1), 1);
    for (i = 0; i < L; i++) a[i] = LOGICAL(abs_)[i] == 1;
    t = (unsigned char *) R_alloc((size_t) (n > 0 ? n : 1), 1);
    const int *h = maske(handel, n, "trig_run: handel");
    ctx_init(&cx);
    st = sl_trig_run(&cx, n, L, XLENGTH(V), REAL(V), XLENGTH(abs_), a, XLENGTH(thr), REAL(thr), XLENGTH(grp),
                     (const int32_t *) INTEGER(grp), int1_strict(modus, "trig_run: modus"),
                     int1_strict(regel, "trig_run: regel"), Rf_isNull(handel) ? 0 : XLENGTH(handel), h, n, t);
    finish(&cx, st, 0);
    out = PROTECT(Rf_allocVector(LGLSXP, n));
    for (i = 0; i < n; i++) LOGICAL(out)[i] = t[i];
    UNPROTECT(1);
    return out;
}

}  /* extern "C" */

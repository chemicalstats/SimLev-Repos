/* python/src/_ext_sim_eingang.cpp -- geprüfte Eingänge der Hüllen der Tagesengine, ihrer Vorbereitung und Auswertung
 * im Modul simlev._ext (Bereich SIM; die Methodentabelle simlev_ext_sim_methods in _ext_sim.cpp zeigt hierher). Jede
 * Hülle liest aus ihren Argumenten Länge und Vorhandensein der Felder, die die Rechenfunktionen lesen oder schreiben,
 * lässt sie vom Kern prüfen (core/slc_sim_eingang.h, dieselben Prüfungen wie für R und Julia) und ruft danach die
 * Hülle mit der Rechnung in _ext_sim.cpp (Namensraum sim_rechnung, gleiche Argumente); die dort vorhandenen Prüfungen
 * bleiben. Getrennt von _ext_sim.cpp, weil dort jeder zusätzliche Code die Entscheidungen des Inliners in den
 * Rechenfunktionen verschiebt (Grund in core/cabi_sim.h). Typfehler meldet ext::get wie in _ext_sim.cpp. Die Hülle
 * des Auslösers (slc_trig_run) steht ganz hier: sie ruft nur sl_trig_run und gibt die Längen ihrer Puffer mit. */

#include "_ext_common.h"

#include <cstdint>

#include "core/slc_sim_chk.h"
#include "core/slc_sim_eingang.h"

extern "C" {
#include "_ext_slc_hull.h"   /* ctx_init, finish */
}

namespace sim_rechnung {   // Hüllen mit der Rechnung (_ext_sim.cpp)
PyObject* e_engine_run(PyObject*, PyObject* a);
PyObject* e_dates_flags(PyObject*, PyObject* a);
PyObject* e_evaluate(PyObject*, PyObject* a);
PyObject* e_xirr(PyObject*, PyObject* a);
PyObject* e_run_prepared(PyObject*, PyObject* a);
PyObject* r_wrapper_nav(PyObject*, PyObject* args);
}  // namespace sim_rechnung

namespace {

// Feld o (None: fehlt) mit der Zahl seiner Werte
bool feld(PyObject* o, char kind, const char* fn, const char* name, sl_sim_feld& f) {
    f.da = o != Py_None;
    f.n = 0;
    if (o == Py_None) return true;
    ext::Buf b;
    if (!ext::get(o, b, kind, false, fn, name)) return false;
    f.n = (int64_t) b.n;
    return true;
}

// Liste je Anlage (None: fehlt; Elemente None: ohne Feld): Zahl, Zahl der Elemente nicht None, gemeinsame Länge
bool zeiger(PyObject* o, const char* fn, const char* name, sl_sim_zeiger& z) {
    z.da = o != Py_None;
    z.np = z.k = z.n_je = 0;
    if (o == Py_None) return true;
    if (!PyList_Check(o)) {
        PyErr_Format(PyExc_TypeError, "%s: Listen erwartet", fn);
        return false;
    }
    z.np = PyList_GET_SIZE(o);
    for (Py_ssize_t a = 0; a < z.np; a++) {
        PyObject* v = PyList_GET_ITEM(o, a);
        if (v == Py_None) continue;
        ext::Buf b;
        if (!ext::get(v, b, 'd', false, fn, name)) return false;
        if (z.k == 0) z.n_je = (int64_t) b.n;
        else if (z.n_je != (int64_t) b.n) z.n_je = -1;
        z.k++;
    }
    return true;
}

bool pruefen(sl_ctx& cx, int st) { return finish(&cx, st) == 0; }

// Eingabe der Tagesengine: Tupel mit den 16 Argumenten von sim_engine_run (Aufbau wie engine_args in _ext_sim.cpp);
// *n Tage (Länge von day)
bool engine(PyObject* a, const char* fn_kern, int64_t* n) {
    PyObject *o_prep, *o_day, *o_prices, *o_sb, *o_ss, *o_ew, *o_br, *o_ai, *o_ad, *o_ci, *o_cd, *o_fees, *o_tot0,
        *o_tp, *o_zve, *o_rep;
    if (!PyArg_UnpackTuple(a, "sim_engine_run", 16, 16, &o_prep, &o_day, &o_prices, &o_sb, &o_ss, &o_ew, &o_br, &o_ai,
                           &o_ad, &o_ci, &o_cd, &o_fees, &o_tot0, &o_tp, &o_zve, &o_rep))
        return false;
    const char* fn = "sim_engine_run";
    if (!PyTuple_Check(o_prep) || PyTuple_GET_SIZE(o_prep) != 9) {
        PyErr_SetString(PyExc_TypeError, "sim_engine_run: prep muss ein Tupel mit 9 Angaben sein");
        return false;
    }
    PyObject* x[9];
    for (int k = 0; k < 9; k++) x[k] = PyTuple_GET_ITEM(o_prep, k);
    sl_sim_engine_ein e;
    sl_sim_feld day;
    ext::Buf bpi;   // Werte von pi liest der Kern
    if (!feld(o_day, 'd', fn, "day", day) || !zeiger(o_prices, fn, "prices", e.price) ||
        !zeiger(o_sb, fn, "sig_buy", e.sig_buy) || !zeiger(o_ss, fn, "sig_sell", e.sig_sell) ||
        !zeiger(o_ew, fn, "event_w", e.event_w) || !zeiger(o_br, fn, "base_rates", e.base_rates) ||
        !zeiger(o_rep, fn, "reports", e.reports) || !feld(o_ai, 'i', fn, "ai", e.ai) ||
        !feld(o_ad, 'd', fn, "ad", e.ad) || !feld(o_ci, 'i', fn, "ci", e.ci) || !feld(o_cd, 'd', fn, "cd", e.cd) ||
        !feld(o_fees, 'd', fn, "fees", e.fees) || !feld(o_tot0, 'd', fn, "tot0", e.tot0) ||
        !feld(o_tp, 'd', fn, "tariff_par", e.tariff_par) || !feld(o_zve, 'd', fn, "zve", e.zve) ||
        (x[0] != Py_None && !ext::get(x[0], bpi, 'i', false, fn, "pi")) || !feld(x[1], 'd', fn, "pd", e.pd) ||
        !feld(x[2], 'd', fn, "start", e.start) || !feld(x[3], 'i', fn, "filled", e.filled) ||
        !feld(x[4], 'i', fn, "event", e.event) || !feld(x[5], 'd', fn, "d_days", e.d_days) ||
        !feld(x[6], 'i', fn, "d_dcode", e.d_dcode) || !feld(x[7], 'd', fn, "b_days", e.b_days) ||
        !feld(x[8], 'i', fn, "b_dcode", e.b_dcode))
        return false;
    e.n = day.n;
    e.na = e.price.np;
    e.zve.n /= 2;   // Paare wie I.n_zve
    e.pi = x[0] != Py_None ? (const int32_t*) bpi.i() : nullptr;
    e.n_pi = (int64_t) bpi.n;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_engine(&cx, fn_kern, &e))) return false;
    *n = e.n;
    return true;
}

}  // namespace

namespace sim_eingang {

/* sim_engine_run: Argumente wie e_engine_run */
PyObject* g_engine_run(PyObject* self, PyObject* a) {
    int64_t n;
    if (!engine(a, "setup_prepared", &n)) return nullptr;
    return sim_rechnung::e_engine_run(self, a);
}

/* sim_dates_flags(dates, si, start, days, dcode, liquidate) wie e_dates_flags */
PyObject* g_dates_flags(PyObject* self, PyObject* a) {
    PyObject *o_dates, *o_si, *o_days, *o_dcode;
    double start;
    int liquidate;
    if (!PyArg_ParseTuple(a, "OOdOOi:sim_dates_flags", &o_dates, &o_si, &start, &o_days, &o_dcode, &liquidate))
        return nullptr;
    const char* fn = "sim_dates_flags";
    ext::Buf bsi;
    sl_sim_feld days, dcode;
    if (!ext::get(o_si, bsi, 'i', false, fn, "si") || !feld(o_days, 'd', fn, "days", days) ||
        !feld(o_dcode, 'i', fn, "dcode", dcode))
        return nullptr;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_sched(&cx, (int64_t) bsi.n, (const int32_t*) bsi.i(), days.n, days.da, dcode.n,
                                        dcode.da)))
        return nullptr;
    return sim_rechnung::e_dates_flags(self, a);
}

/* sim_evaluate(total, flows, worth, money, price, day, filled, sc, status_money, n_buys, n_sells, rf, rf_ok) wie
 * e_evaluate */
PyObject* g_evaluate(PyObject* self, PyObject* a) {
    PyObject *o_tot, *o_fl, *o_wo, *o_mo, *o_px, *o_day, *o_filled, *o_sc, *o_sm, *o_nb, *o_ns, *o_rf;
    int rf_ok;
    if (!PyArg_ParseTuple(a, "OOOOOOOOOOOOi:sim_evaluate", &o_tot, &o_fl, &o_wo, &o_mo, &o_px, &o_day, &o_filled,
                          &o_sc, &o_sm, &o_nb, &o_ns, &o_rf, &rf_ok))
        return nullptr;
    const char* fn = "sim_evaluate";
    sl_sim_eval_ein e;
    if (!zeiger(o_tot, fn, "total", e.total) || !zeiger(o_fl, fn, "flows", e.flows) ||
        !zeiger(o_wo, fn, "worth", e.worth) || !zeiger(o_mo, fn, "money", e.money) ||
        !zeiger(o_px, fn, "price", e.price) || !feld(o_day, 'd', fn, "day", e.day) ||
        !feld(o_filled, 'i', fn, "filled", e.filled) || !feld(o_sm, 'd', fn, "status_money", e.status_money) ||
        !feld(o_nb, 'd', fn, "n_buys", e.n_buys) || !feld(o_ns, 'd', fn, "n_sells", e.n_sells) ||
        !feld(o_rf, 'd', fn, "rf", e.rf))
        return nullptr;
    e.n = e.day.n;
    e.na = e.total.np;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_eval(&cx, &e))) return nullptr;
    return sim_rechnung::e_evaluate(self, a);
}

/* sim_xirr(t, amount, end_value, horizon) wie e_xirr */
PyObject* g_xirr(PyObject* self, PyObject* a) {
    PyObject *o_t, *o_a;
    double end_value, horizon;
    if (!PyArg_ParseTuple(a, "OOdd:sim_xirr", &o_t, &o_a, &end_value, &horizon)) return nullptr;
    sl_sim_feld t, amount;
    if (!feld(o_t, 'd', "sim_xirr", "t", t) || !feld(o_a, 'd', "sim_xirr", "amount", amount)) return nullptr;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_xirr(&cx, t.n, t.da, amount.n, amount.da))) return nullptr;
    return sim_rechnung::e_xirr(self, a);
}

/* sim_run_prepared(engine, ev) wie e_run_prepared */
PyObject* g_run_prepared(PyObject* self, PyObject* a) {
    PyObject *o_eng, *o_ev;
    if (!PyArg_UnpackTuple(a, "sim_run_prepared", 2, 2, &o_eng, &o_ev)) return nullptr;
    if (!PyTuple_Check(o_eng) || !PyTuple_Check(o_ev) || PyTuple_GET_SIZE(o_ev) != 5) {
        PyErr_SetString(PyExc_TypeError, "sim_run_prepared: Tupel erwartet");
        return nullptr;
    }
    const char* fn = "sim_run_prepared";
    int64_t n;
    sl_sim_static_ein s;
    if (!engine(o_eng, "run_prepared", &n) || !feld(PyTuple_GET_ITEM(o_ev, 0), 'd', fn, "day", s.day) ||
        !feld(PyTuple_GET_ITEM(o_ev, 1), 'i', fn, "filled", s.filled) ||
        !feld(PyTuple_GET_ITEM(o_ev, 3), 'd', fn, "rf", s.rf))
        return nullptr;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_static(&cx, "run_prepared", n, &s))) return nullptr;
    return sim_rechnung::e_run_prepared(self, a);
}

/* wrapper_nav_core(G, day, yr, fee, pf, S, d0, nav, gross, fee_t, acc, paid, hwm) wie r_wrapper_nav: n = Länge von G */
PyObject* g_wrapper_nav(PyObject* self, PyObject* args) {
    PyObject *oG, *od, *oy, *o1, *o2, *o3, *o4, *o5, *o6;
    double fee, pf, S, d0;
    const char* fn = "wrapper_nav_core";
    if (!PyArg_ParseTuple(args, "OOOddddOOOOOO:wrapper_nav_core", &oG, &od, &oy, &fee, &pf, &S, &d0, &o1, &o2, &o3, &o4,
                          &o5, &o6))
        return nullptr;
    sl_sim_feld G, day, yr;
    if (!feld(oG, 'd', fn, "G", G) || !feld(od, 'd', fn, "day", day) || !feld(oy, 'i', fn, "yr", yr)) return nullptr;
    sl_ctx cx;
    ctx_init(&cx);
    if (!pruefen(cx, sl_sim_pruef_wrapper_nav(&cx, G.n, day.n, yr.n))) return nullptr;
    return sim_rechnung::r_wrapper_nav(self, args);
}


#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what, opt) hull_buf((o), (v), (w), 4, "il", (len), (what), (opt))

/* slc_trig_run(V (nleaf x n, Teil je Zeile), abs uint8, thr, grp int32, modus, regel, handel int32 | None,
 * trig uint8) */
PyObject* g_trig_run(PyObject* self, PyObject* args)
{
    PyObject *V, *a, *t, *g, *h, *tr;
    int modus, regel, st;
    Py_buffer vV = {}, va = {}, vt = {}, vg = {}, vh = {}, vtr = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOiiOO", &V, &a, &t, &g, &modus, &regel, &h, &tr)) return NULL;
    if (DBUF(t, &vt, 0, -1, "thr") < 0) return NULL;
    const Py_ssize_t L = vt.len / 8;
    if (BBUF(a, &va, 0, L, "abs") < 0) { rel(&vt); return NULL; }
    if (IBUF(g, &vg, 0, L, "grp", 0) < 0) { rel(&vt); rel(&va); return NULL; }
    if (BBUF(tr, &vtr, 1, -1, "trig") < 0) { rel(&vt); rel(&va); rel(&vg); return NULL; }
    const Py_ssize_t n = vtr.len;
    if (DBUF(V, &vV, 0, n * L, "V") < 0) { rel(&vt); rel(&va); rel(&vg); rel(&vtr); return NULL; }
    if (IBUF(h, &vh, 0, n, "handel", 1) < 0) { rel(&vt); rel(&va); rel(&vg); rel(&vtr); rel(&vV); return NULL; }
    ctx_init(&cx);
    st = sl_trig_run(&cx, n, L, vV.len / 8, (const double *) vV.buf, va.len, (const unsigned char *) va.buf,
                     vt.len / 8, (const double *) vt.buf, vg.len / 4, (const int32_t *) vg.buf, modus, regel,
                     h == Py_None ? 0 : vh.len / 4, h == Py_None ? NULL : (const int *) vh.buf, vtr.len,
                     (unsigned char *) vtr.buf);
    rel(&vt); rel(&va); rel(&vg); rel(&vtr); rel(&vV); rel(&vh);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

#undef DBUF
#undef BBUF
#undef IBUF

}  // namespace sim_eingang

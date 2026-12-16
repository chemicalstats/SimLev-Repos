/* python/src/_ext_sze.cpp -- Hüllen des Bereichs SZE im Modul simlev._ext (Methodentabelle simlev_ext_sze_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_sze_research.h nur fuer die Rechenart des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_sze_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_sze_research.h), je Rechenart eine Funktion
// mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _sze_scenarios.py)
// ---------------------------------------------------------------------------

namespace {

// sze_scenario_risk(x, n, alpha, out): Risikokennzahlen von scenario_risk (op 25): x = (r, q) je n, Quantile mit
// Toleranz, CVaR nach Rockafellar und Uryasev -> out 8 (rv_scen_risk)
PyObject* py_sze_scenario_risk(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, alpha;
    if (!PyArg_ParseTuple(args, "OddO:sze_scenario_risk", &ox, &n, &alpha, &oout)) return nullptr;
    const double par[2] = {n, alpha};
    return ext::rv_call("sze_scenario_risk", 25, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_25(nx, x, 2, par, nout, out, nullptr);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_sze_scen.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }

/* slc_scen_crisis(P, n, k, day, w, cs, ce, rebalance, ok uint8 (nc), se int32 (2 nc), res ((4 + k) nc)) */
static PyObject *slc_scen_crisis(PyObject *self, PyObject *args)
{
    PyObject *o[5], *out[3];
    long long n, k;
    int reb, st;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOOOOpOOO", &o[0], &n, &k, &o[1], &o[2], &o[3], &o[4], &reb, &out[0], &out[1], &out[2]))
        return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * k), "P");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "day");
    if (r == 0) r = DBUF(o[2], &b[2], 0, (Py_ssize_t) k, "w");
    if (r == 0) r = DBUF(o[3], &b[3], 0, -1, "cs");
    const Py_ssize_t nc = b[3].len / 8;
    if (r == 0) r = DBUF(o[4], &b[4], 0, nc, "ce");
    if (r == 0) r = BBUF(out[0], &b[5], 1, nc, "ok");
    if (r == 0) r = IBUF(out[1], &b[6], 1, 2 * nc, "se");
    if (r == 0) r = DBUF(out[2], &b[7], 1, (4 + (Py_ssize_t) k) * nc, "res");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_scen_crisis(&cx, n, k, (int64_t) (b[0].len / 8), (const double *) b[0].buf, (const double *) b[1].buf,
                        (const double *) b[2].buf, nc, (const double *) b[3].buf, (int64_t) (b[4].len / 8),
                        (const double *) b[4].buf, reb, 0, NULL, (unsigned char *) b[5].buf, (int64_t) (b[6].len / 4),
                        (int32_t *) b[6].buf, (int64_t) (b[7].len / 8), (double *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef LBUF

extern "C" {

PyMethodDef simlev_ext_sze_methods[] = {
    {"slc_scen_crisis", slc_scen_crisis, METH_VARARGS,
     "slc_scen_crisis(P, n, k, day, w, cs, ce, rebalance, ok, se, res)  (seit 1.7.0)"},
    {"sze_scenario_risk", py_sze_scenario_risk, METH_VARARGS, "sze_scenario_risk(x, n, alpha, out): op 25"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_aus.cpp -- Hüllen des Bereichs AUS im Modul simlev._ext (Methodentabelle simlev_ext_aus_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_aus_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne
 * Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_aus_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_aus_research.h), je Rechenart eine Funktion mit
// benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _aus_withdrawal.py,
// _dsh_dashboard.py, _aus_deep_analysis.py und _aus_analysis_tests.py))
// ---------------------------------------------------------------------------

namespace {

// aus_twr(x, n, a, nt, art, base, out): Index und Tagesrenditen aus Depotwert und Zahlungen (op 37, result_index und
// .dashboard_returns): x = (w (n), F (n x a), t (nt, 0 oder n)), art 0 result_index / 1 .dashboard_returns, base -> out
// 2 n bzw. (n - 1) + 2 n
PyObject* py_aus_twr(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, a, nt, art, base;
    if (!PyArg_ParseTuple(args, "OdddddO:aus_twr", &ox, &n, &a, &nt, &art, &base, &oout)) return nullptr;
    const double par[5] = {n, a, nt, art, base};
    return ext::rv_call("aus_twr", 37, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_37(nx, x, 5, par, nout, out, nullptr);
    });
}

// aus_da_deflate(x, n, nc, nw, nf, inflation, out): .da_deflate (op 59 Art 0): x = (Tage (n), Preisindex (nc, 0 oder
// n), Werte (n), Depotwert (nw), Zahlungen (nf)), inflation (bei nc = 0) -> out 2 + 2 n + nw + nf (Merker NA, erste
// Zeile mit Wert, Faktor, reale Reihen)
PyObject* py_aus_da_deflate(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, nc, nw, nf, inflation;
    if (!PyArg_ParseTuple(args, "OdddddO:aus_da_deflate", &ox, &n, &nc, &nw, &nf, &inflation, &oout)) return nullptr;
    const double par[6] = {0, n, nc, nw, nf, inflation};
    return ext::rv_call("aus_da_deflate", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_0(nx, x, 6, par, nout, out);
    });
}

// aus_da_mwrr(x, n, nf, start, out): .da_mwrr (op 59 Art 1): x = (Tage (n), Depotwert (n), Zahlungen (nf)), start ->
// out 5 + 2 n (Code, CAGR, Horizont, Endwert, Zahl der Zahlungen, Zeiten, Betraege von .xirr_rate)
PyObject* py_aus_da_mwrr(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, nf, start;
    if (!PyArg_ParseTuple(args, "OdddO:aus_da_mwrr", &ox, &n, &nf, &start, &oout)) return nullptr;
    const double par[4] = {1, n, nf, start};
    return ext::rv_call("aus_da_mwrr", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_1(nx, x, 4, par, nout, out);
    });
}

// aus_da_trades(x, nb, out): sum(buys) + sum(sells) (op 59 Art 2): x = (buys (nb), sells) -> out 1
PyObject* py_aus_da_trades(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nb;
    if (!PyArg_ParseTuple(args, "OdO:aus_da_trades", &ox, &nb, &oout)) return nullptr;
    const double par[2] = {2, nb};
    return ext::rv_call("aus_da_trades", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_2(nx, x, 2, par, nout, out);
    });
}

// aus_season_means(x, nr, out): colMeans(M[, 1:12], na.rm = TRUE) (op 59 Art 3): x = M (nr x 12, spaltenweise) -> out
// 12
PyObject* py_aus_season_means(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nr;
    if (!PyArg_ParseTuple(args, "OdO:aus_season_means", &ox, &nr, &oout)) return nullptr;
    const double par[2] = {3, nr};
    return ext::rv_call("aus_season_means", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_3(nx, x, 2, par, nout, out);
    });
}

// aus_dd_line(x, out): v / cummax(v) - 1 (op 59 Art 4) -> out nx
PyObject* py_aus_dd_line(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:aus_dd_line", &ox, &oout)) return nullptr;
    const double par[1] = {4};
    return ext::rv_call("aus_dd_line", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_4(nx, x, 1, par, nout, out);
    });
}

// aus_heatmap_ends(x, m, max_years, out): Jahresenden von result_heatmap (op 60 Art 3): x = (Tage (m), filled (m),
// Werte (m)), max_years -> out 2 m + 6 (ohne Luecken, Jahre, Haltedauer, Zahl k, Jahresenden, Werte)
PyObject* py_aus_heatmap_ends(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m, max_years;
    if (!PyArg_ParseTuple(args, "OddO:aus_heatmap_ends", &ox, &m, &max_years, &oout)) return nullptr;
    const double par[3] = {3, m, max_years};
    return ext::rv_call("aus_heatmap_ends", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_3(nx, x, 3, par, nout, out);
    });
}

// aus_heatmap_matrix(x, k, ny, H, out): Matrix und Zusammenfassung von result_heatmap (op 60 Art 4): x = (Jahresenden
// (k), Werte (k)), ny Jahre, H Haltedauern -> out ny H + 5 H + ny + 1
PyObject* py_aus_heatmap_matrix(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double k, ny, H;
    if (!PyArg_ParseTuple(args, "OdddO:aus_heatmap_matrix", &ox, &k, &ny, &H, &oout)) return nullptr;
    const double par[4] = {4, k, ny, H};
    return ext::rv_call("aus_heatmap_matrix", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_4(nx, x, 4, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_aus_da.h"
#include "core/slc_gka_kal.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define DOPT(o, v, len, what) hull_buf((o), (v), 0, 8, "d", (len), (what), 1)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich wie int */
static int int_ok(Py_ssize_t v, const char *fn, const char *arg)
{
    if (v >= -2147483647 - 1 && v <= 2147483647) return 1;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [-2147483648, 2147483647]", fn, arg, v);
    return 0;
}

/* slc_da_rf(day, rate, kk int32 (1-basiert), defl | None, r (nk - 1), cum (n), n_nan int64 (2)) -> ann */
static PyObject *slc_da_rf(PyObject *self, PyObject *args)
{
    PyObject *o[7];
    Py_buffer v[7] = {};
    double ann = 0;
    int st, r, k;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOOO", &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6])) return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, n, "rate");
    if (r == 0) r = IBUF(o[2], &v[2], 0, -1, "kk");
    const Py_ssize_t nk = r == 0 ? v[2].len / 4 : 0;
    if (r == 0) r = DOPT(o[3], &v[3], n, "defl");
    if (r == 0) r = DBUF(o[4], &v[4], 1, nk > 0 ? nk - 1 : 0, "r");
    if (r == 0) r = DBUF(o[5], &v[5], 1, n, "cum");
    if (r == 0) r = LBUF(o[6], &v[6], 1, 2, "n_nan");
    if (r < 0) { for (k = 0; k < 7; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_rf(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf,
                  v[3].obj ? v[3].len / 8 : 0, v[3].obj ? (const double *) v[3].buf : NULL, nk,
                  (const int32_t *) v[2].buf, v[4].len / 8, (double *) v[4].buf, &ann, (double *) v[5].buf,
                  v[6].len / 8, (int64_t *) v[6].buf);
    for (k = 0; k < 7; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ann);
}

/* slc_da_periods(day, value, unit 1 Monat / 2 Jahr, idx int64 (n), ret (n)) -> m */
static PyObject *slc_da_periods(PyObject *self, PyObject *args)
{
    PyObject *o[4];
    int unit, st, r, k;
    Py_buffer v[4] = {};
    int64_t m = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOO", &o[0], &o[1], &unit, &o[2], &o[3])) return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, n, "value");
    if (r == 0) r = LBUF(o[2], &v[2], 1, n, "idx");
    if (r == 0) r = DBUF(o[3], &v[3], 1, n, "ret");
    if (r < 0) { for (k = 0; k < 4; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = (unit == 1 || unit == 2)
             ? sl_da_periods(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf,
                             unit == 1 ? SL_KAL_MONAT : SL_KAL_JAHR, &m, (int64_t *) v[2].buf, (double *) v[3].buf)
             : sl_fail(&cx, SL_EARG, "interner Fehler: da_periods unit");
    for (k = 0; k < 4; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

/* slc_da_drawdowns(day, value, rows int32 (3 cap), depth (cap), days (3 cap)) -> nd; cap = (n + 1) // 2 + 1, Felder
 * nd x 3 spaltenweise in den ersten 3 nd Plaetzen */
static PyObject *slc_da_drawdowns(PyObject *self, PyObject *args)
{
    PyObject *o[5];
    int st, r, k;
    Py_buffer v[5] = {};
    int64_t nd = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOO", &o[0], &o[1], &o[2], &o[3], &o[4])) return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8, cap = (n + 1) / 2 + 1;
    r = DBUF(o[1], &v[1], 0, n, "value");
    if (r == 0) r = IBUF(o[2], &v[2], 1, 3 * cap, "rows");
    if (r == 0) r = DBUF(o[3], &v[3], 1, cap, "depth");
    if (r == 0) r = DBUF(o[4], &v[4], 1, 3 * cap, "days");
    if (r < 0) { for (k = 0; k < 5; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_drawdowns(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, &nd, v[2].len / 4,
                         (int32_t *) v[2].buf, v[3].len / 8, (double *) v[3].buf, v[4].len / 8, (double *) v[4].buf);
    for (k = 0; k < 5; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) nd);
}

/* slc_da_metrics(day, value, handel int32 (n), rate, defl | None, b0, ppy, levels, out (28 + 4 nlev), lgl int32 (2),
 * rw int64 (5)) */
static PyObject *slc_da_metrics(PyObject *self, PyObject *args)
{
    PyObject *o[9];
    double b0, ppy;
    int st, r, k;
    Py_buffer v[9] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOddOOOO", &o[0], &o[1], &o[2], &o[3], &o[4], &b0, &ppy, &o[5], &o[6], &o[7], &o[8]))
        return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, n, "value");
    if (r == 0) r = IBUF(o[2], &v[2], 0, n, "handel");
    if (r == 0) r = DBUF(o[3], &v[3], 0, n, "rate");
    if (r == 0) r = DOPT(o[4], &v[4], n, "defl");
    if (r == 0) r = DBUF(o[5], &v[5], 0, -1, "levels");
    const Py_ssize_t nl = r == 0 ? v[5].len / 8 : 0;
    if (r == 0) r = DBUF(o[6], &v[6], 1, SL_DA_NKZ + 4 * nl, "out");
    if (r == 0) r = IBUF(o[7], &v[7], 1, 2, "lgl");
    if (r == 0) r = LBUF(o[8], &v[8], 1, 5, "rw");
    if (r == 0 && !int_ok(nl, "sl_da_metrics", "nlev")) r = -1;
    if (r < 0) { for (k = 0; k < 9; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_metrics(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, v[2].len / 4,
                       (const int *) v[2].buf, v[3].len / 8, (const double *) v[3].buf, v[4].obj ? v[4].len / 8 : 0,
                       v[4].obj ? (const double *) v[4].buf : NULL, b0, ppy, (int) nl, (const double *) v[5].buf, 0,
                       v[6].len / 8, (double *) v[6].buf, v[7].len / 4, (int *) v[7].buf, v[8].len / 8,
                       (int64_t *) v[8].buf);
    for (k = 0; k < 9; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_da_rolling(day, value, cum, day_b | None, val_b | None, w, row int32 (n + 1), out (6 (n + 1))) -> (m, n_nach_ende);
 * out m x 6 spaltenweise in den ersten 6 m Plaetzen */
static PyObject *slc_da_rolling(PyObject *self, PyObject *args)
{
    PyObject *o[7];
    long long w;
    int st, r, k;
    Py_buffer v[7] = {};
    int64_t m = 0, ne = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOLOO", &o[0], &o[1], &o[2], &o[3], &o[4], &w, &o[5], &o[6])) return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, n, "value");
    if (r == 0) r = DBUF(o[2], &v[2], 0, n, "cum");
    if (r == 0) r = DOPT(o[3], &v[3], -1, "day_b");
    const Py_ssize_t nb = r == 0 && v[3].obj ? v[3].len / 8 : 0;
    if (r == 0) r = DOPT(o[4], &v[4], v[3].obj ? nb : -1, "val_b");
    if (r == 0) r = IBUF(o[5], &v[5], 1, n + 1, "row");
    if (r == 0) r = DBUF(o[6], &v[6], 1, 6 * (n + 1), "out");
    if (r < 0) { for (k = 0; k < 7; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_rolling(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, v[2].len / 8,
                       (const double *) v[2].buf, nb, nb ? (const double *) v[3].buf : NULL, nb ? v[4].len / 8 : 0,
                       nb ? (const double *) v[4].buf : NULL, (int64_t) w, 1, &m, (int32_t *) v[5].buf, v[6].len / 8,
                       (double *) v[6].buf, &ne);
    for (k = 0; k < 7; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LL)", (long long) m, (long long) ne);
}

/* slc_da_benchmark(day_s, val_s, handel_s int32 (ns), rate (ns), defl | None, day_b, val_b, handel_b int32 (nb), ppy,
 * cagr_s, cagr_b, out (14), sd0 int32 (3), n_nan int64 (2)) -> (nkeep, code) */
static PyObject *slc_da_benchmark(PyObject *self, PyObject *args)
{
    PyObject *o[11];
    double ppy, cs, cb;
    int st, r, k, code = 0;
    Py_buffer v[11] = {};
    int64_t nk = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOOOOdddOOO", &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &o[7], &ppy, &cs, &cb,
                          &o[8], &o[9], &o[10]))
        return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day_s") < 0) return NULL;
    const Py_ssize_t ns = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, ns, "val_s");
    if (r == 0) r = IBUF(o[2], &v[2], 0, ns, "handel_s");
    if (r == 0) r = DBUF(o[3], &v[3], 0, ns, "rate");
    if (r == 0) r = DOPT(o[4], &v[4], ns, "defl");
    if (r == 0) r = DBUF(o[5], &v[5], 0, -1, "day_b");
    const Py_ssize_t nb = r == 0 ? v[5].len / 8 : 0;
    if (r == 0) r = DBUF(o[6], &v[6], 0, nb, "val_b");
    if (r == 0) r = IBUF(o[7], &v[7], 0, nb, "handel_b");
    if (r == 0) r = DBUF(o[8], &v[8], 1, 14, "out");
    if (r == 0) r = IBUF(o[9], &v[9], 1, 3, "sd0");
    if (r == 0) r = LBUF(o[10], &v[10], 1, 2, "n_nan");
    if (r < 0) { for (k = 0; k < 11; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_benchmark(&cx, ns, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, v[2].len / 4,
                         (const int *) v[2].buf, v[3].len / 8, (const double *) v[3].buf, v[4].obj ? v[4].len / 8 : 0,
                         v[4].obj ? (const double *) v[4].buf : NULL, nb, (const double *) v[5].buf, v[6].len / 8,
                         (const double *) v[6].buf, v[7].len / 4, (const int *) v[7].buf, ppy, cs, cb,
                         1 /* seit 1.7.0 */, v[8].len / 8, (double *) v[8].buf, &nk, v[9].len / 4, (int *) v[9].buf,
                         v[10].len / 8,
                         (int64_t *) v[10].buf, &code);
    for (k = 0; k < 11; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) nk, code);
}

/* slc_da_cor(n int64 (k), day, val (hintereinander), Cd (k k), Cm (k k), sd0 int32 (2)[, handel int32 (hintereinander;
 * seit 1.7.0 Regel 1)]) -> code */
static PyObject *slc_da_cor(PyObject *self, PyObject *args)
{
    PyObject *o[7];
    int st, r, k, code = 1;
    Py_buffer v[7] = {};
    int64_t nc = 0, nm = 0, tot = 0;
    sl_ctx cx;
    (void) self;
    o[6] = Py_None;
    if (!PyArg_ParseTuple(args, "OOOOOO|O", &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6])) return NULL;
    if (LBUF(o[0], &v[0], 0, -1, "n") < 0) return NULL;
    const Py_ssize_t kk = v[0].len / 8;
    for (Py_ssize_t j = 0; j < kk; j++) tot += ((const int64_t *) v[0].buf)[j];
    r = kk >= 1 ? 0 : (PyErr_SetString(PyExc_TypeError, "interner Fehler: da_cor n"), -1);
    if (r == 0) r = DBUF(o[1], &v[1], 0, tot, "day");
    if (r == 0) r = DBUF(o[2], &v[2], 0, tot, "val");
    if (r == 0) r = DBUF(o[3], &v[3], 1, kk * kk, "Cd");
    if (r == 0) r = DBUF(o[4], &v[4], 1, kk * kk, "Cm");
    if (r == 0) r = IBUF(o[5], &v[5], 1, 2, "sd0");
    if (r == 0 && o[6] != Py_None) r = IBUF(o[6], &v[6], 0, tot, "handel");
    if (r == 0 && !int_ok(kk, "sl_da_cor", "k")) r = -1;
    if (r < 0) { for (k = 0; k < 7; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_cor(&cx, (int) kk, (const int64_t *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, v[2].len / 8,
                   (const double *) v[2].buf, o[6] != Py_None ? v[6].len / 4 : 0,
                   o[6] != Py_None ? (const int *) v[6].buf : NULL, o[6] != Py_None ? 1 : 0, &nc, &nm, v[3].len / 8,
                   (double *) v[3].buf, v[4].len / 8, (double *) v[4].buf, v[5].len / 4, (int *) v[5].buf, &code);
    for (k = 0; k < 7; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(code);
}

/* slc_da_reihe(day, value, rows int64 (n)) -> (m, n_ohne, n_doppelt, code); rows 1-basiert */
static PyObject *slc_da_reihe(PyObject *self, PyObject *args)
{
    PyObject *o[3];
    int st, r, k, code = 0;
    Py_buffer v[3] = {};
    int64_t m = 0, no = 0, nd = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &o[0], &o[1], &o[2])) return NULL;
    if (DBUF(o[0], &v[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = v[0].len / 8;
    r = DBUF(o[1], &v[1], 0, n, "value");
    if (r == 0) r = LBUF(o[2], &v[2], 1, n, "rows");
    if (r < 0) { for (k = 0; k < 3; k++) rel(&v[k]); return NULL; }
    ctx_init(&cx);
    st = sl_da_reihe(&cx, n, (const double *) v[0].buf, v[1].len / 8, (const double *) v[1].buf, &m,
                     (int64_t *) v[2].buf, &no, &nd, &code);
    for (k = 0; k < 3; k++) rel(&v[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LLLi)", (long long) m, (long long) no, (long long) nd, code);
}

}  /* extern "C" */

#undef DBUF
#undef DOPT
#undef IBUF
#undef LBUF

extern "C" {

PyMethodDef simlev_ext_aus_methods[] = {
    {"slc_da_rf", slc_da_rf, METH_VARARGS, "slc_da_rf(day, rate, kk, defl, r, cum, n_nan) -> ann"},
    {"slc_da_periods", slc_da_periods, METH_VARARGS, "slc_da_periods(day, value, unit, idx, ret) -> m"},
    {"slc_da_drawdowns", slc_da_drawdowns, METH_VARARGS, "slc_da_drawdowns(day, value, rows, depth, days) -> nd"},
    {"slc_da_metrics", slc_da_metrics, METH_VARARGS, "slc_da_metrics(day, value, handel, rate, defl, b0, ppy, levels, out, lgl, rw)"},
    {"slc_da_rolling", slc_da_rolling, METH_VARARGS, "slc_da_rolling(day, value, cum, day_b, val_b, w, row, out) -> (m, n_nach_ende)"},
    {"slc_da_benchmark", slc_da_benchmark, METH_VARARGS,
     "slc_da_benchmark(day_s, val_s, handel_s, rate, defl, day_b, val_b, handel_b, ppy, cagr_s, cagr_b, out, sd0, n_nan) -> (nkeep, code)"},
    {"slc_da_cor", slc_da_cor, METH_VARARGS, "slc_da_cor(n, day, val, Cd, Cm, sd0) -> code"},
    {"slc_da_reihe", slc_da_reihe, METH_VARARGS, "slc_da_reihe(day, value, rows) -> (m, n_ohne, n_doppelt, code)"},
    {"aus_twr", py_aus_twr, METH_VARARGS, "aus_twr(x, n, a, nt, art, base, out): op 37"},
    {"aus_da_deflate", py_aus_da_deflate, METH_VARARGS, "aus_da_deflate(x, n, nc, nw, nf, inflation, out): op 59 Art 0"},
    {"aus_da_mwrr", py_aus_da_mwrr, METH_VARARGS, "aus_da_mwrr(x, n, nf, start, out): op 59 Art 1"},
    {"aus_da_trades", py_aus_da_trades, METH_VARARGS, "aus_da_trades(x, nb, out): op 59 Art 2"},
    {"aus_season_means", py_aus_season_means, METH_VARARGS, "aus_season_means(x, nr, out): op 59 Art 3"},
    {"aus_dd_line", py_aus_dd_line, METH_VARARGS, "aus_dd_line(x, out): op 59 Art 4"},
    {"aus_heatmap_ends", py_aus_heatmap_ends, METH_VARARGS, "aus_heatmap_ends(x, m, max_years, out): op 60 Art 3"},
    {"aus_heatmap_matrix", py_aus_heatmap_matrix, METH_VARARGS, "aus_heatmap_matrix(x, k, ny, H, out): op 60 Art 4"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

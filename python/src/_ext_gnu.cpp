/* python/src/_ext_gnu.cpp -- Hüllen des Bereichs GNU im Modul simlev._ext (Methodentabelle simlev_ext_gnu_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_gnu_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne
 * Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_gnu_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gnu_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _sim_base.py, _ent_sensitivity.py, _pz_kon.py, _pz_por.py, _ind_indicators.py, _ind_signals.py)
// ---------------------------------------------------------------------------

namespace {

// gnu_moments(x, na_rm, excess, regel, out): Schiefe und Kurtosis (op 38): x, na_rm 0/1, excess 0/1, regel 0/1
// (Rauschschwelle) -> out 4 (Schiefe, Kurtosis, je Merker NA)
PyObject* py_gnu_moments(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na_rm, excess, regel;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_moments", &ox, &na_rm, &excess, &regel, &oout)) return nullptr;
    const double par[3] = {na_rm, excess, regel};
    return ext::rv_call("gnu_moments", 38, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_38(nx, x, 3, par, nout, out, nullptr);
    });
}

// gnu_pow1m(x, na, nb, extra, out): (1 + a)^b - 1 (op 39 Form 1): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung
// -> out max(na, nb) (0, wenn eines leer ist)
PyObject* py_gnu_pow1m(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, extra;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_pow1m", &ox, &na, &nb, &extra, &oout)) return nullptr;
    const double par[4] = {1, na, nb, extra};
    return ext::rv_call("gnu_pow1m", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_cagr_q(x, na, nb, extra, out): a^(1 / b) - 1 (op 39 Form 2): x = (a, b) mit na bzw. nb Werten, extra ohne Wirkung
// -> out max(na, nb)
PyObject* py_gnu_cagr_q(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, extra;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_cagr_q", &ox, &na, &nb, &extra, &oout)) return nullptr;
    const double par[4] = {2, na, nb, extra};
    return ext::rv_call("gnu_cagr_q", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_log1mr2(x, na, nb, extra, out): log(1 - a^2) (op 39 Form 3): x = a mit na Werten, nb = 0, extra ohne Wirkung ->
// out na + 1 (zuletzt die Zahl der NaN)
PyObject* py_gnu_log1mr2(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, extra;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_log1mr2", &ox, &na, &nb, &extra, &oout)) return nullptr;
    const double par[4] = {3, na, nb, extra};
    return ext::rv_call("gnu_log1mr2", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_geo_ret(x, na, nb, extra, out): prod(1 + a) - 1 (op 39 Form 4): x = a mit na Werten, nb = 0, extra ohne Wirkung
// -> out 1
PyObject* py_gnu_geo_ret(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, extra;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_geo_ret", &ox, &na, &nb, &extra, &oout)) return nullptr;
    const double par[4] = {4, na, nb, extra};
    return ext::rv_call("gnu_geo_ret", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_geo_ann(x, na, nb, yrs, out): prod(1 + a)^(1 / yrs) - 1 (op 39 Form 5): x = a mit na Werten, nb = 0 -> out 1
PyObject* py_gnu_geo_ann(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, yrs;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_geo_ann", &ox, &na, &nb, &yrs, &oout)) return nullptr;
    const double par[4] = {5, na, nb, yrs};
    return ext::rv_call("gnu_geo_ann", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_near_eq(x, na, nb, tol, out): Vergleich |a - b| <= tol max(1, |a|, |b|) (op 39 Form 6): x = (a, b) mit na bzw. nb
// Werten -> out max(na, nb) (1, 0, NA)
PyObject* py_gnu_near_eq(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double na, nb, tol;
    if (!PyArg_ParseTuple(args, "OdddO:gnu_near_eq", &ox, &na, &nb, &tol, &oout)) return nullptr;
    const double par[4] = {6, na, nb, tol};
    return ext::rv_call("gnu_near_eq", 39, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_39(nx, x, 4, par, nout, out, nullptr);
    });
}

// gnu_werktage(x, vektor, k, c4, w, out): Hinweise der Handelstage (op 62 Art 1): vektor 0 (x Tagesnummern, k) bzw. 1
// (c4, w) -> out 3
PyObject* py_gnu_werktage(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double vektor, k, c4, w;
    if (!PyArg_ParseTuple(args, "OddddO:gnu_werktage", &ox, &vektor, &k, &c4, &w, &oout)) return nullptr;
    const double par[5] = {1, vektor, k, c4, w};
    return ext::rv_call("gnu_werktage", 62, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_tsp_1(nx, x, 5, par, nout, out);
    });
}

// gnu_weekend(x, out): Wochenendtage (Sa, So) zu Tagesnummern x, nur mit einem Sonntag (op 65 Art 1) -> out nx (0/1)
PyObject* py_gnu_weekend(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:gnu_weekend", &ox, &oout)) return nullptr;
    const double par[1] = {1};
    return ext::rv_call("gnu_weekend", 65, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_svix_1(nx, x, 1, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "core/slc_gnu_rbase.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

static PyObject *nomem(void) { return PyErr_NoMemory(); }

/* sum, prod, mean, var: (x[, narm]) -> float */
static PyObject *slc_r_sum(PyObject *self, PyObject *args)
{
    PyObject *x;
    int narm = 0, kind;
    double r;
    Py_buffer v = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "Oii", &x, &kind, &narm)) return NULL;
    if (DBUF(x, &v, 0, -1, "x") < 0) return NULL;
    switch (kind) {
    case 0: r = sl_r_sum(NITEMS(v), (const double *) v.buf, narm); break;
    case 1: r = sl_r_prod(NITEMS(v), (const double *) v.buf, narm); break;
    case 2: r = sl_r_mean(NITEMS(v), (const double *) v.buf); break;
    default: r = sl_r_var(NITEMS(v), (const double *) v.buf); break;
    }
    rel(&v);
    return PyFloat_FromDouble(r);
}

static PyObject *slc_r_mean_int(PyObject *self, PyObject *args)
{
    PyObject *x;
    double r;
    Py_buffer v = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &x)) return NULL;
    if (LBUF(x, &v, 0, -1, "x") < 0) return NULL;
    r = sl_r_mean_int(NITEMS(v), (const int64_t *) v.buf);
    rel(&v);
    return PyFloat_FromDouble(r);
}

/* cumsum, cumprod, cummax, cummin: (kind, x, out) */
static PyObject *slc_r_cum(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    int kind;
    Py_buffer vx = {}, vo = {};
    Py_ssize_t n;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOO", &kind, &x, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    n = NITEMS(vx);
    if (DBUF(o, &vo, 1, n, "Ausgabe") < 0) { rel(&vx); return NULL; }
    switch (kind) {
    case 0: sl_r_cumsum(n, (const double *) vx.buf, (double *) vo.buf); break;
    case 1: sl_r_cumprod(n, (const double *) vx.buf, (double *) vo.buf); break;
    case 2: sl_r_cummax(n, (const double *) vx.buf, (double *) vo.buf); break;
    default: sl_r_cummin(n, (const double *) vx.buf, (double *) vo.buf); break;
    }
    rel(&vx); rel(&vo);
    Py_RETURN_NONE;
}

/* colSums/rowSums: (x, nr, nc, narm, mean, rows, out) */
static PyObject *slc_r_margsums(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    Py_ssize_t nr, nc;
    int narm, mean, rows, st = 0;
    Py_buffer vx = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnpppO", &x, &nr, &nc, &narm, &mean, &rows, &o)) return NULL;
    if (nr < 0 || nc < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: Dimension negativ"); return NULL; }
    if (DBUF(x, &vx, 0, nr * nc, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, rows ? nr : nc, "Ausgabe") < 0) { rel(&vx); return NULL; }
    sl_ctx_init(&cx);
    if (rows)
        st = sl_r_rowsums(&cx, nr, nc, (int64_t) NITEMS(vx), (const double *) vx.buf, narm, mean, (double *) vo.buf);
    else
        st = sl_r_colsums(&cx, nr, nc, (int64_t) NITEMS(vx), (const double *) vx.buf, narm, mean, (double *) vo.buf);
    rel(&vx); rel(&vo);
    if (st == SL_ENOMEM) return nomem();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    Py_RETURN_NONE;
}

/* fma(a, b, c) der libm (seit 1.7.0): Ersatz fuer math.fma, das es erst ab Python 3.13 gibt */
static PyObject *slc_fma(PyObject *self, PyObject *args)
{
    double a, b, c;
    (void) self;
    if (!PyArg_ParseTuple(args, "ddd", &a, &b, &c)) return NULL;
    return PyFloat_FromDouble(sl_fma_libm(a, b, c));
}

/* order: (keys, n, nkey, dec (int32), nalast, out int64) -> nout (C-Name py_*: slc_r_order ist die innere
 * Kernfunktion) */
static PyObject *py_r_order(PyObject *self, PyObject *args)
{
    PyObject *k, *d, *o;
    Py_ssize_t n;
    int nkey, nalast, st;
    int64_t nout = 0;
    Py_buffer vk = {}, vd = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniOiO", &k, &n, &nkey, &d, &nalast, &o)) return NULL;
    if (n < 0 || nkey < 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: Dimension"); return NULL; }
    if (DBUF(k, &vk, 0, n * nkey, "Schluessel") < 0) return NULL;
    if (get_buf(d, &vd, 0, 4, "i", nkey, "decreasing") < 0) { rel(&vk); return NULL; }
    if (LBUF(o, &vo, 1, n, "Ausgabe") < 0) { rel(&vk); rel(&vd); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_order(&cx, n, nkey, (int64_t) NITEMS(vk), (const double *) vk.buf, (int64_t) NITEMS(vd),
                    (const int *) vd.buf, nalast, (int64_t *) vo.buf, &nout);
    rel(&vk); rel(&vd); rel(&vo);
    if (st == SL_ENOMEM) return nomem();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return PyLong_FromLongLong((long long) nout);
}

static PyObject *slc_r_rank(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    int ties, st;
    Py_buffer vx = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &x, &ties, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); return NULL; }
    st = sl_r_rank(NITEMS(vx), (const double *) vx.buf, ties, (double *) vo.buf);
    rel(&vx); rel(&vo);
    if (st) return nomem();
    Py_RETURN_NONE;
}

/* psort: (x beschreibbar, k int64) */
static PyObject *slc_r_psort(PyObject *self, PyObject *args)
{
    PyObject *x, *k;
    int st;
    Py_buffer vx = {}, vk = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &x, &k)) return NULL;
    if (DBUF(x, &vx, 1, -1, "x") < 0) return NULL;
    if (LBUF(k, &vk, 0, -1, "partial") < 0) { rel(&vx); return NULL; }
    st = sl_r_psort(NITEMS(vx), (double *) vx.buf, NITEMS(vk), (const int64_t *) vk.buf);
    rel(&vx); rel(&vk);
    if (st == SL_EARG) {   /* seit 1.6.4 */
        PyErr_SetString(PyExc_ValueError, "interner Fehler: partial ausserhalb 1 ... length(x)");
        return NULL;
    }
    if (st) return nomem();
    Py_RETURN_NONE;
}

static PyObject *slc_r_quantile(PyObject *self, PyObject *args)
{
    PyObject *x, *p, *o;
    int type, st;
    Py_buffer vx = {}, vp = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiO", &x, &p, &type, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(p, &vp, 0, -1, "probs") < 0) { rel(&vx); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vp), "Ausgabe") < 0) { rel(&vx); rel(&vp); return NULL; }
    st = sl_r_quantile(NITEMS(vx), (const double *) vx.buf, NITEMS(vp), (const double *) vp.buf, type, (double *) vo.buf);
    rel(&vx); rel(&vp); rel(&vo);
    if (st == SL_ENOMEM) return nomem();
    if (st) { PyErr_SetString(PyExc_ValueError, "interner Fehler: type"); return NULL; }
    Py_RETURN_NONE;
}

static PyObject *slc_r_tabulate(PyObject *self, PyObject *args)
{
    PyObject *b, *o;
    Py_buffer vb = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &b, &o)) return NULL;
    if (DBUF(b, &vb, 0, -1, "bin") < 0) return NULL;
    if (LBUF(o, &vo, 1, -1, "Ausgabe") < 0) { rel(&vb); return NULL; }
    sl_r_tabulate(NITEMS(vb), (const double *) vb.buf, NITEMS(vo), (int64_t *) vo.buf);
    rel(&vb); rel(&vo);
    Py_RETURN_NONE;
}

static PyObject *slc_r_findinterval(PyObject *self, PyObject *args)
{
    PyObject *v, *x, *o;
    int rc, ai, lo;
    Py_buffer vv = {}, vx = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpppO", &v, &x, &rc, &ai, &lo, &o)) return NULL;
    if (DBUF(v, &vv, 0, -1, "vec") < 0) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) { rel(&vv); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vv); rel(&vx); return NULL; }
    sl_r_findinterval(NITEMS(vv), (const double *) vv.buf, NITEMS(vx), (const double *) vx.buf, rc, ai, lo,
                      (double *) vo.buf);
    rel(&vv); rel(&vx); rel(&vo);
    Py_RETURN_NONE;
}

/* cov: (x, n, ncx, y oder None, ncy, use, kendall, cor, ans) -> sd0 */
static PyObject *slc_r_cov(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *a;
    Py_ssize_t n, ncx, ncy;
    int use, kendall, cor, st, sd0 = 0;
    Py_buffer vx = {}, vy = {}, va = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnOniiiO", &x, &n, &ncx, &y, &ncy, &use, &kendall, &cor, &a)) return NULL;
    if (n < 0 || ncx < 0 || ncy < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: Dimension negativ"); return NULL; }
    if (y == Py_None) ncy = ncx;
    if (DBUF(x, &vx, 0, n * ncx, "x") < 0) return NULL;
    if (y != Py_None && DBUF(y, &vy, 0, n * ncy, "y") < 0) { rel(&vx); return NULL; }
    if (DBUF(a, &va, 1, ncx * ncy, "Ausgabe") < 0) { rel(&vx); rel(&vy); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_cov(&cx, n, ncx, (int64_t) NITEMS(vx), (const double *) vx.buf, ncy,
                  y == Py_None ? 0 : (int64_t) NITEMS(vy), y == Py_None ? NULL : (const double *) vy.buf,
                  use, kendall, cor, (int64_t) NITEMS(va), (double *) va.buf, &sd0);
    rel(&vx); rel(&vy); rel(&va);
    if (st == SL_ENOMEM) return nomem();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return PyBool_FromLong(sd0);
}

/* weitere long-double-Wege (slc_gnu_rbase_num.cpp), wie Julia */

/* Zahlteil von R_strtod: (s bytes) -> (Wert, gelesene Bytes oder -1, Betrag > DBL_MAX) */
static PyObject *slc_r_strtod_num(PyObject *self, PyObject *args)
{
    (void) self;
    const char *s;
    Py_ssize_t ls;
    if (!PyArg_ParseTuple(args, "y#", &s, &ls)) return NULL;
    int64_t used = 0;
    int gt = 0;
    const double v = sl_r_strtod_num(s, (int64_t) ls, &used, &gt);
    return Py_BuildValue("dLO", v, (long long) used, gt ? Py_True : Py_False);
}

/* long-double-Teil von x1 %% x2 bzw. x1 %/% x2 (endliche Operanden) */
static PyObject *slc_r_fmod_ld(PyObject *self, PyObject *args)
{
    double x1, x2;
    (void) self;
    if (!PyArg_ParseTuple(args, "dd", &x1, &x2)) return NULL;
    return PyFloat_FromDouble(sl_r_fmod_ld(x1, x2));
}

static PyObject *slc_r_idiv_ld(PyObject *self, PyObject *args)
{
    double x1, x2;
    (void) self;
    if (!PyArg_ParseTuple(args, "dd", &x1, &x2)) return NULL;
    return PyFloat_FromDouble(sl_r_idiv_ld(x1, x2));
}

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

#define PY_SSIZE_T_CLEAN

#include <vector>

#include "core/slc_gnu_rbase2.h"

extern "C" {

static inline int get_buf2(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                           Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

/* dist: (x, nr, nc, method, p, out) -> warn (C-Namen py_* hier und unten: slc_r_* sind innere Kernfunktionen) */
static PyObject *py_r_dist(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    Py_ssize_t nr, nc;
    int method, warn = 0, st;
    double p;
    Py_buffer vx = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnidO", &x, &nr, &nc, &method, &p, &o)) return NULL;
    if (nr < 0 || nc < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: Dimension negativ"); return NULL; }
    if (DBUF(x, &vx, 0, nr * nc, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, nr * (nr - 1) / 2, "Ausgabe") < 0) { rel(&vx); return NULL; }
    sl_ctx_init(&cx);
    Py_BEGIN_ALLOW_THREADS
    st = sl_r_dist(&cx, nr, nc, (int64_t) NITEMS(vx), (const double *) vx.buf, method, p, (int64_t) NITEMS(vo),
                   (double *) vo.buf, &warn);
    Py_END_ALLOW_THREADS
    rel(&vx); rel(&vo);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return PyBool_FromLong(warn);
}

/* hclust: (n, iopt, membr, diss, merge, height, order) */
static PyObject *py_r_hclust(PyObject *self, PyObject *args)
{
    PyObject *m, *d, *mg, *h, *o;
    Py_ssize_t n;
    int iopt, st;
    Py_buffer vm = {}, vd = {}, vmg = {}, vh = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "niOOOOO", &n, &iopt, &m, &d, &mg, &h, &o)) return NULL;
    if (n < 2) { PyErr_SetString(PyExc_ValueError, "interner Fehler: n < 2"); return NULL; }
    if (DBUF(m, &vm, 0, n, "members") < 0) return NULL;
    if (DBUF(d, &vd, 0, n * (n - 1) / 2, "diss") < 0) { rel(&vm); return NULL; }
    if (LBUF(mg, &vmg, 1, 2 * (n - 1), "merge") < 0 || DBUF(h, &vh, 1, n - 1, "height") < 0
        || LBUF(o, &vo, 1, n, "order") < 0) {
        rel(&vm); rel(&vd); rel(&vmg); rel(&vh);
        return NULL;
    }
    sl_ctx_init(&cx);
    Py_BEGIN_ALLOW_THREADS
    st = sl_r_hclust(&cx, n, iopt, (const double *) vm.buf, (int64_t) NITEMS(vd), (const double *) vd.buf,
                     (int64_t) NITEMS(vmg), (int64_t *) vmg.buf, (int64_t) NITEMS(vh), (double *) vh.buf,
                     (int64_t *) vo.buf);
    Py_END_ALLOW_THREADS
    rel(&vm); rel(&vd); rel(&vmg); rel(&vh); rel(&vo);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    Py_RETURN_NONE;
}

/* .bincode: (x, breaks, right, include_lowest, out) */
static PyObject *slc_r_bincode(PyObject *self, PyObject *args)
{
    PyObject *x, *b, *o;
    int right, il;
    Py_buffer vx = {}, vb = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OOppO", &x, &b, &right, &il, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(b, &vb, 0, -1, "breaks") < 0) { rel(&vx); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); rel(&vb); return NULL; }
    sl_r_bincode(NITEMS(vx), (const double *) vx.buf, NITEMS(vb), (const double *) vb.buf, right, il, (double *) vo.buf);
    rel(&vx); rel(&vb); rel(&vo);
    Py_RETURN_NONE;
}

/* seq.int(from, to, length.out): (from, to, out) */
static PyObject *slc_r_seq_len(PyObject *self, PyObject *args)
{
    PyObject *o;
    double from, to;
    Py_buffer vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "ddO", &from, &to, &o)) return NULL;
    if (DBUF(o, &vo, 1, -1, "Ausgabe") < 0) return NULL;
    sl_r_seq_len(from, to, NITEMS(vo), (double *) vo.buf);
    rel(&vo);
    Py_RETURN_NONE;
}

/* seq.default(from, to, length.out = len(out)): (from, to, out) (seit 1.7.0) */
static PyObject *slc_r_seq_out(PyObject *self, PyObject *args)
{
    PyObject *o;
    double from, to;
    Py_buffer vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "ddO", &from, &to, &o)) return NULL;
    if (DBUF(o, &vo, 1, -1, "Ausgabe") < 0) return NULL;
    sl_r_seq_out(from, to, NITEMS(vo), (double *) vo.buf);
    rel(&vo);
    Py_RETURN_NONE;
}

/* seq.default(from, to, by): (from, to, by, out|None) -> (Code, n) (seit 1.7.0) */
static PyObject *py_r_seq_by(PyObject *self, PyObject *args)
{
    PyObject *o = Py_None;
    double from, to, by;
    int64_t n = 0;
    int st, code = 0;
    Py_buffer vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "ddd|O", &from, &to, &by, &o)) return NULL;
    sl_ctx_init(&cx);
    st = sl_r_seq_by(&cx, from, to, by, &n, 0, NULL, &code);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    if (o == Py_None || code != 0) return Py_BuildValue("(iL)", code, (long long) n);
    if (DBUF(o, &vo, 1, n, "Ausgabe") < 0) return NULL;
    st = sl_r_seq_by(&cx, from, to, by, &n, (int64_t) NITEMS(vo), (double *) vo.buf, &code);
    rel(&vo);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return Py_BuildValue("(iL)", code, (long long) n);
}

/* cut(x, nb - 1): (x, right, include_lowest, br (nb), code (len(x))|None) -> (Code, leer) (seit 1.7.0) */
static PyObject *slc_r_cut_n(PyObject *self, PyObject *args)
{
    PyObject *x, *b, *o = Py_None;
    int right, il, st, leer = 0;
    Py_buffer vx = {}, vb = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OppO|O", &x, &right, &il, &b, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(b, &vb, 1, -1, "breaks") < 0) { rel(&vx); return NULL; }
    if (NITEMS(vb) < 3) {
        rel(&vx); rel(&vb);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cut_n: weniger als drei Grenzen");
        return NULL;
    }
    if (o != Py_None && DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); rel(&vb); return NULL; }
    st = sl_r_cut_n(NITEMS(vx), (const double *) vx.buf, NITEMS(vb), right, il, (double *) vb.buf,
                    o != Py_None ? (double *) vo.buf : NULL, &leer);
    rel(&vx); rel(&vb);
    if (o != Py_None) rel(&vo);
    return Py_BuildValue("(ii)", st, leer);
}

/* combn: (n, k[, out int32 k x C]) -> C (-1 = mehr als .Machine$integer.max) (seit 1.7.0) */
static PyObject *py_r_combn(PyObject *self, PyObject *args)
{
    PyObject *o = Py_None;
    int n, k, st;
    int64_t c = 0;
    Py_buffer vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "ii|O", &n, &k, &o)) return NULL;
    sl_ctx_init(&cx);
    st = sl_r_combn(&cx, n, k, 0, NULL, &c);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    if (o != Py_None && c > 0) {
        if (hull_buf(o, &vo, 1, 4, "il", c * k, "Ausgabe", 0) < 0) return NULL;
        st = sl_r_combn(&cx, n, k, (int64_t) NITEMS(vo), (int32_t *) vo.buf, &c);
        rel(&vo);
        if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    }
    return PyLong_FromLongLong((long long) c);
}

/* median: (x, narm, isint) -> float oder None (NA) */
static PyObject *slc_r_median(PyObject *self, PyObject *args)
{
    PyObject *x;
    int narm, isint, st;
    double r;
    Py_buffer vx = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "Opp", &x, &narm, &isint)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    st = sl_r_median(NITEMS(vx), (const double *) vx.buf, narm, isint, &r);
    rel(&vx);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) Py_RETURN_NONE;
    return PyFloat_FromDouble(r);
}

/* cor: (x, n, ncx, xmat, y, ncy, ymat, use, method, cor, ans) -> sd0 */
static PyObject *slc_r_cor(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *a;
    Py_ssize_t n, ncx, ncy;
    int xmat, ymat, use, method, cor, st, sd0 = 0;
    Py_buffer vx = {}, vy = {}, va = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnpOnpiipO", &x, &n, &ncx, &xmat, &y, &ncy, &ymat, &use, &method, &cor, &a)) return NULL;
    if (n < 0 || ncx < 0 || ncy < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: Dimension negativ"); return NULL; }
    if (y == Py_None) ncy = ncx;
    if (DBUF(x, &vx, 0, n * ncx, "x") < 0) return NULL;
    if (y != Py_None && DBUF(y, &vy, 0, n * ncy, "y") < 0) { rel(&vx); return NULL; }
    if (DBUF(a, &va, 1, ncx * ncy, "Ausgabe") < 0) { rel(&vx); rel(&vy); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_cor(&cx, n, ncx, (int64_t) NITEMS(vx), (const double *) vx.buf, xmat, ncy,
                  y == Py_None ? 0 : (int64_t) NITEMS(vy), y == Py_None ? NULL : (const double *) vy.buf, ymat,
                  use, method, cor, (int64_t) NITEMS(va), (double *) va.buf, &sd0);
    rel(&vx); rel(&vy); rel(&va);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return PyBool_FromLong(sd0);
}

/* cov2cor: (V, p, out) -> warn */
static PyObject *py_r_cov2cor(PyObject *self, PyObject *args)
{
    PyObject *v, *o;
    Py_ssize_t p;
    int warn = 0, st;
    Py_buffer vv = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnO", &v, &p, &o)) return NULL;
    if (DBUF(v, &vv, 0, p * p, "V") < 0) return NULL;
    if (DBUF(o, &vo, 1, p * p, "Ausgabe") < 0) { rel(&vv); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_cov2cor(&cx, p, (int64_t) NITEMS(vv), (const double *) vv.buf, (int64_t) NITEMS(vo), (double *) vo.buf,
                      &warn);
    rel(&vv); rel(&vo);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return PyBool_FromLong(warn);
}

/* scale: (x, nr, nc, center, cen, scale, sc): x an Ort und Stelle */
static PyObject *py_r_scale(PyObject *self, PyObject *args)
{
    PyObject *x, *c, *s;
    Py_ssize_t nr, nc;
    int center, scale, st;
    Py_buffer vx = {}, vc = {}, vs = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnniOiO", &x, &nr, &nc, &center, &c, &scale, &s)) return NULL;
    if (DBUF(x, &vx, 1, nr * nc, "x") < 0) return NULL;
    if (DBUF(c, &vc, 1, nc, "center") < 0) { rel(&vx); return NULL; }
    if (DBUF(s, &vs, 1, nc, "scale") < 0) { rel(&vx); rel(&vc); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_scale(&cx, nr, nc, (int64_t) NITEMS(vx), (double *) vx.buf, center, (int64_t) NITEMS(vc),
                    (double *) vc.buf, scale, (int64_t) NITEMS(vs), (double *) vs.buf);
    rel(&vx); rel(&vc); rel(&vs);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    Py_RETURN_NONE;
}

/* regularize.values: (x, y, narm, mode, mean, xo, yo, grp) -> (m, nout, collapsed, kept_na) */
static PyObject *py_r_regularize(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *xo, *yo, *g;
    int narm, mode, mean, st, col = 0, kna = 0;
    int64_t m = 0, nout = 0;
    Py_buffer vx = {}, vy = {}, vxo = {}, vyo = {}, vg = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpipOOO", &x, &y, &narm, &mode, &mean, &xo, &yo, &g)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0 || DBUF(xo, &vxo, 1, NITEMS(vx), "xo") < 0
        || DBUF(yo, &vyo, 1, NITEMS(vx), "yo") < 0 || LBUF(g, &vg, 1, NITEMS(vx), "grp") < 0) {
        rel(&vx); rel(&vy); rel(&vxo); rel(&vyo);
        return NULL;
    }
    sl_ctx_init(&cx);
    st = sl_r_regularize(&cx, NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy), (const double *) vy.buf, narm,
                         mode, mean, (double *) vxo.buf, (double *) vyo.buf, (int64_t *) vg.buf, &m, &nout, &col, &kna);
    rel(&vx); rel(&vy); rel(&vxo); rel(&vyo); rel(&vg);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return Py_BuildValue("LLii", (long long) m, (long long) nout, col, kna);
}

/* filter: (x, f, recursive, sides, circular, init, out) */
static PyObject *slc_r_filter(PyObject *self, PyObject *args)
{
    PyObject *x, *f, *ini, *o;
    int rec, sides, circ, st = 0;
    Py_buffer vx = {}, vf = {}, vi = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpipOO", &x, &f, &rec, &sides, &circ, &ini, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(f, &vf, 0, -1, "filter") < 0 || DBUF(ini, &vi, 0, rec ? NITEMS(vf) : -1, "init") < 0
        || DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) {
        rel(&vx); rel(&vf); rel(&vi);
        return NULL;
    }
    sl_ctx_init(&cx);
    if (rec)
        st = sl_r_filter_rec(&cx, NITEMS(vx), (const double *) vx.buf, NITEMS(vf), (const double *) vf.buf,
                             (int64_t) NITEMS(vi), (const double *) vi.buf, (double *) vo.buf);
    else
        sl_r_filter_conv(NITEMS(vx), (const double *) vx.buf, NITEMS(vf), (const double *) vf.buf, sides, circ,
                         (double *) vo.buf);
    rel(&vx); rel(&vf); rel(&vi); rel(&vo);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    Py_RETURN_NONE;
}

/* round/signif eines Werts */
static PyObject *slc_r_fround(PyObject *self, PyObject *args)
{
    double x, d;
    (void) self;
    if (!PyArg_ParseTuple(args, "dd", &x, &d)) return NULL;
    return PyFloat_FromDouble(sl_r_fround(x, d));
}

static PyObject *slc_r_fprec(PyObject *self, PyObject *args)
{
    double x, d;
    (void) self;
    if (!PyArg_ParseTuple(args, "dd", &x, &d)) return NULL;
    return PyFloat_FromDouble(sl_r_fprec(x, d));
}

/* round/signif: (kind, x, digits, out) */
static PyObject *slc_r_round(PyObject *self, PyObject *args)
{
    PyObject *x, *d, *o;
    int kind, st;
    Py_buffer vx = {}, vd = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOO", &kind, &x, &d, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(d, &vd, 0, -1, "digits") < 0) { rel(&vx); return NULL; }
    if (DBUF(o, &vo, 1, (NITEMS(vx) && NITEMS(vd)) ? (NITEMS(vx) > NITEMS(vd) ? NITEMS(vx) : NITEMS(vd)) : 0, "Ausgabe") < 0) {
        rel(&vx); rel(&vd);
        return NULL;
    }
    sl_ctx_init(&cx);
    st = sl_r_round_vec(&cx, kind, NITEMS(vx), (const double *) vx.buf, NITEMS(vd), (const double *) vd.buf,
                        (int64_t) NITEMS(vo), (double *) vo.buf);
    rel(&vx); rel(&vd); rel(&vo);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gnu_methods[] = {
    {"slc_r_sum", slc_r_sum, METH_VARARGS, "slc_r_sum(x, kind, narm) -> float (kind 0 sum, 1 prod, 2 mean, 3 var)"},
    {"slc_r_mean_int", slc_r_mean_int, METH_VARARGS, "slc_r_mean_int(x int64) -> float"},
    {"slc_r_cum", slc_r_cum, METH_VARARGS, "slc_r_cum(kind, x, out): 0 cumsum, 1 cumprod, 2 cummax, 3 cummin"},
    {"slc_r_margsums", slc_r_margsums, METH_VARARGS, "slc_r_margsums(x, nr, nc, narm, mean, rows, out)"},
    {"slc_fma", slc_fma, METH_VARARGS, "slc_fma(a, b, c) -> fma der libm (a * b + c, einmal gerundet)"},
    {"slc_r_order", py_r_order, METH_VARARGS, "slc_r_order(keys, n, nkey, dec, nalast, out) -> nout"},
    {"slc_r_rank", slc_r_rank, METH_VARARGS, "slc_r_rank(x, ties, out)"},
    {"slc_r_psort", slc_r_psort, METH_VARARGS, "slc_r_psort(x, k): sort(x, partial = k) an Ort und Stelle"},
    {"slc_r_quantile", slc_r_quantile, METH_VARARGS, "slc_r_quantile(x, p, type, out)"},
    {"slc_r_tabulate", slc_r_tabulate, METH_VARARGS, "slc_r_tabulate(bin, out)"},
    {"slc_r_findinterval", slc_r_findinterval, METH_VARARGS, "slc_r_findinterval(vec, x, rc, ai, lo, out)"},
    {"slc_r_cov", slc_r_cov, METH_VARARGS, "slc_r_cov(x, n, ncx, y, ncy, use, kendall, cor, ans) -> sd0"},
    {"slc_r_strtod_num", slc_r_strtod_num, METH_VARARGS, "slc_r_strtod_num(s bytes) -> (Wert, Bytes, > DBL_MAX) (R_strtod)"},
    {"slc_r_fmod_ld", slc_r_fmod_ld, METH_VARARGS, "slc_r_fmod_ld(x1, x2) -> long-double-Teil von %%"},
    {"slc_r_idiv_ld", slc_r_idiv_ld, METH_VARARGS, "slc_r_idiv_ld(x1, x2) -> long-double-Teil von %/%"},
    {"slc_r_dist", py_r_dist, METH_VARARGS, "slc_r_dist(x, nr, nc, method, p, out) -> warn (dist wie R)"},
    {"slc_r_hclust", py_r_hclust, METH_VARARGS, "slc_r_hclust(n, iopt, members, diss, merge, height, order)"},
    {"slc_r_bincode", slc_r_bincode, METH_VARARGS, "slc_r_bincode(x, breaks, right, include_lowest, out) (.bincode wie R)"},
    {"slc_r_seq_len", slc_r_seq_len, METH_VARARGS, "slc_r_seq_len(from, to, out): seq.int(from, to, length.out = len(out))"},
    {"slc_r_median", slc_r_median, METH_VARARGS, "slc_r_median(x, narm, isint) -> float | None (NA)"},
    {"slc_r_seq_out", slc_r_seq_out, METH_VARARGS, "slc_r_seq_out(from, to, out): seq.default(from, to, length.out = len(out))"},
    {"slc_r_combn", py_r_combn, METH_VARARGS, "slc_r_combn(n, k[, out]) -> C: utils::combn(n, k) als k x C (int32)"},
    {"slc_r_seq_by", py_r_seq_by, METH_VARARGS, "slc_r_seq_by(from, to, by[, out]) -> (code, n): seq.default(from, to, by)"},
    {"slc_r_cut_n", slc_r_cut_n, METH_VARARGS, "slc_r_cut_n(x, right, include_lowest, breaks[, code]) -> (code, leer): cut(x, k)"},
    {"slc_r_cor", slc_r_cor, METH_VARARGS, "slc_r_cor(x, n, ncx, xmat, y, ncy, ymat, use, method, cor, ans) -> sd0"},
    {"slc_r_cov2cor", py_r_cov2cor, METH_VARARGS, "slc_r_cov2cor(V, p, out) -> warn"},
    {"slc_r_scale", py_r_scale, METH_VARARGS, "slc_r_scale(x, nr, nc, center, cen, scale, sc)"},
    {"slc_r_regularize", py_r_regularize, METH_VARARGS, "slc_r_regularize(x, y, narm, mode, mean, xo, yo, grp) -> (m, nout, collapsed, kept_na)"},
    {"slc_r_filter", slc_r_filter, METH_VARARGS, "slc_r_filter(x, f, recursive, sides, circular, init, out)"},
    {"slc_r_fround", slc_r_fround, METH_VARARGS, "slc_r_fround(x, digits) -> round(x, digits) wie R"},
    {"slc_r_fprec", slc_r_fprec, METH_VARARGS, "slc_r_fprec(x, digits) -> signif(x, digits) wie R"},
    {"slc_r_round", slc_r_round, METH_VARARGS, "slc_r_round(kind, x, digits, out): 0 round, 1 signif wie R"},
    {"gnu_moments", py_gnu_moments, METH_VARARGS, "gnu_moments(x, na_rm, excess, regel, out): op 38"},
    {"gnu_pow1m", py_gnu_pow1m, METH_VARARGS, "gnu_pow1m(x, na, nb, extra, out): op 39 Form 1"},
    {"gnu_cagr_q", py_gnu_cagr_q, METH_VARARGS, "gnu_cagr_q(x, na, nb, extra, out): op 39 Form 2"},
    {"gnu_log1mr2", py_gnu_log1mr2, METH_VARARGS, "gnu_log1mr2(x, na, nb, extra, out): op 39 Form 3"},
    {"gnu_geo_ret", py_gnu_geo_ret, METH_VARARGS, "gnu_geo_ret(x, na, nb, extra, out): op 39 Form 4"},
    {"gnu_geo_ann", py_gnu_geo_ann, METH_VARARGS, "gnu_geo_ann(x, na, nb, yrs, out): op 39 Form 5"},
    {"gnu_near_eq", py_gnu_near_eq, METH_VARARGS, "gnu_near_eq(x, na, nb, tol, out): op 39 Form 6"},
    {"gnu_werktage", py_gnu_werktage, METH_VARARGS, "gnu_werktage(x, vektor, k, c4, w, out): op 62 Art 1"},
    {"gnu_weekend", py_gnu_weekend, METH_VARARGS, "gnu_weekend(x, out): op 65 Art 1"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

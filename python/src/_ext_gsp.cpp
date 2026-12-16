/* python/src/_ext_gsp.cpp -- Hüllen des Bereichs GSP im Modul simlev._ext (Methodentabelle simlev_ext_gsp_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gkx_ctx.h"
#include "core/slc_gzu_rng.h"
#include "core/slc_gsp_special.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, 0); }

#define NITEMS(v) ((v).len / (v).itemsize)

/* ── Zustand ── */

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

/* ── Verteilungen: (x, out, Parameter ...) ── */

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);
typedef int (*norm_fn)(sl_ctx *, int64_t, const double *, double, double, int, double *);

static int io_bufs(PyObject *x, PyObject *out, Py_buffer *xi, Py_buffer *o)
{
    if (get_buf(x, xi, 0, 8, "d", "x (float64)") < 0) return -1;
    if (get_buf(out, o, 1, 8, "d", "Ausgabe (float64)") < 0) { PyBuffer_Release(xi); return -1; }
    if (NITEMS(*xi) != NITEMS(*o)) {
        PyBuffer_Release(xi); PyBuffer_Release(o);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: Ein- und Ausgabe ungleich lang");
        return -1;
    }
    return 0;
}

static PyObject *unary(PyObject *args, unary_fn f)
{
    PyObject *x, *out;
    Py_buffer xi, o;
    sl_ctx cx;
    int rc;
    if (!PyArg_ParseTuple(args, "OO", &x, &out)) return NULL;
    if (io_bufs(x, out, &xi, &o) < 0) return NULL;
    ctx_init(&cx);
    rc = f(&cx, (int64_t) NITEMS(o), (const double *) xi.buf, (double *) o.buf);
    PyBuffer_Release(&xi);
    PyBuffer_Release(&o);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *two_par(PyObject *args, norm_fn f)
{
    PyObject *x, *out;
    double a, b;
    int flag, rc;
    Py_buffer xi, o;
    sl_ctx cx;
    if (!PyArg_ParseTuple(args, "OOddp", &x, &out, &a, &b, &flag)) return NULL;
    if (io_bufs(x, out, &xi, &o) < 0) return NULL;
    ctx_init(&cx);
    rc = f(&cx, (int64_t) NITEMS(o), (const double *) xi.buf, a, b, flag, (double *) o.buf);
    PyBuffer_Release(&xi);
    PyBuffer_Release(&o);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_pnorm(PyObject *s, PyObject *a) { (void) s; return two_par(a, sl_pnorm); }
static PyObject *slc_qnorm(PyObject *s, PyObject *a) { (void) s; return two_par(a, sl_qnorm); }
static PyObject *slc_dnorm(PyObject *s, PyObject *a) { (void) s; return two_par(a, sl_dnorm); }
static PyObject *slc_pbeta(PyObject *s, PyObject *a) { (void) s; return two_par(a, sl_pbeta); }
static PyObject *slc_erfc(PyObject *s, PyObject *a) { (void) s; return unary(a, sl_erfc_v); }
static PyObject *slc_lgamma(PyObject *s, PyObject *a) { (void) s; return unary(a, sl_lgamma); }
static PyObject *slc_plogis(PyObject *s, PyObject *a) { (void) s; return unary(a, sl_plogis); }
static PyObject *slc_qlogis(PyObject *s, PyObject *a) { (void) s; return unary(a, sl_qlogis); }

}  /* extern "C" */

#undef NITEMS

#define PY_SSIZE_T_CLEAN

#include "core/slc_gpa_prep.h"

extern "C" {

static inline int buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                      const char *what, int opt)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, opt); }

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);
static PyObject *tdist_mt(PyObject *args, tmt_fn f)
{
    PyObject *x, *out;
    double df;
    int lower, nt, st;
    Py_buffer bx, bo;
    sl_ctx cx;
    if (!PyArg_ParseTuple(args, "OOdpi", &x, &out, &df, &lower, &nt)) return NULL;
    if (buf(x, &bx, 0, 8, "d", "x (float64)", 0) < 0) return NULL;
    if (buf(out, &bo, 1, 8, "d", "Ausgabe (float64)", 0) < 0) { rel(&bx); return NULL; }
    if (N(bx) != N(bo)) { rel(&bx); rel(&bo); PyErr_SetString(PyExc_TypeError, "interner Fehler: Ein- und Ausgabe ungleich lang"); return NULL; }
    ctx_init(&cx);
    st = f(&cx, N(bo), (const double *) bx.buf, df, lower, (double *) bo.buf, nt);
    rel(&bx); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}
static PyObject *slc_qt_mt(PyObject *s, PyObject *a) { (void) s; return tdist_mt(a, sl_qt_mt); }
static PyObject *slc_pt_mt(PyObject *s, PyObject *a) { (void) s; return tdist_mt(a, sl_pt_mt); }

}  /* extern "C" */

#undef N

extern "C" {

PyMethodDef simlev_ext_gsp_methods[] = {
    {"slc_pnorm", slc_pnorm, METH_VARARGS, "slc_pnorm(x, out, mu, sd, lower)"},
    {"slc_qnorm", slc_qnorm, METH_VARARGS, "slc_qnorm(p, out, mu, sd, lower)"},
    {"slc_dnorm", slc_dnorm, METH_VARARGS, "slc_dnorm(x, out, mu, sd, log)"},
    {"slc_pbeta", slc_pbeta, METH_VARARGS, "slc_pbeta(x, out, a, b, lower)"},
    {"slc_erfc", slc_erfc, METH_VARARGS, "slc_erfc(x, out)"},
    {"slc_lgamma", slc_lgamma, METH_VARARGS, "slc_lgamma(x, out)"},
    {"slc_plogis", slc_plogis, METH_VARARGS, "slc_plogis(x, out)"},
    {"slc_qlogis", slc_qlogis, METH_VARARGS, "slc_qlogis(p, out)"},
    {"slc_qt_mt", slc_qt_mt, METH_VARARGS, "slc_qt_mt(p, out, df, lower, nthreads)"},
    {"slc_pt_mt", slc_pt_mt, METH_VARARGS, "slc_pt_mt(q, out, df, lower, nthreads)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

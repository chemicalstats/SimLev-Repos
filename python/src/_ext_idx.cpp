/* python/src/_ext_idx.cpp -- Hüllen des Bereichs IDX im Modul simlev._ext (Methodentabelle simlev_ext_idx_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_idx_idx.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* bis zu 8 Felder je Aufruf; alle am Ende freigeben */
typedef struct { Py_buffer b[8]; int k; } felder;

static void frei(felder *f) { int i; for (i = 0; i < f->k; i++) rel(&f->b[i]); f->k = 0; }

/* float64-Feld der Laenge len (-1: beliebig); opt: None erlaubt (dann NULL) */
static int feld(felder *f, PyObject *o, int w, Py_ssize_t len, int opt, const char *what, double **p)
{
    Py_buffer *v = &f->b[f->k];
    if (hull_buf(o, v, w, 8, "d", len, what, opt) < 0) { frei(f); return -1; }
    f->k++;
    *p = v->obj ? (double *) v->buf : NULL;
    return 0;
}

/* Startwert: None = erster Kurs */
static int start_(PyObject *o, int *hat, double *s)
{
    if (o == Py_None) { *hat = 0; *s = 0.0; return 0; }
    *hat = 1; *s = PyFloat_AsDouble(o);
    return (*s == -1.0 && PyErr_Occurred()) ? -1 : 0;
}

/* slc_idx_bond(y, day, maturity, m, exact, start, out, dur, cvx) -> bad */
static PyObject *slc_idx_bond(PyObject *self, PyObject *args)
{
    PyObject *y, *day, *out, *dur, *cvx;
    double mat, m, start, *py, *pd, *po, *pu, *pc;
    int exact, st;
    int64_t n, bad = 0;
    felder f;
    sl_ctx cx;
    (void) self;
    f.k = 0;
    if (!PyArg_ParseTuple(args, "OOddpdOOO", &y, &day, &mat, &m, &exact, &start, &out, &dur, &cvx)) return NULL;
    if (feld(&f, y, 0, -1, 0, "y (float64)", &py) < 0) return NULL;
    n = N(f.b[0]);
    if (feld(&f, day, 0, n, 0, "day (float64)", &pd) < 0 || feld(&f, out, 1, n, 0, "out (float64)", &po) < 0 ||
        feld(&f, dur, 1, n, 0, "dur (float64)", &pu) < 0 || feld(&f, cvx, 1, n, 0, "cvx (float64)", &pc) < 0)
        return NULL;
    ctx_init(&cx);
    st = sl_idx_bond(&cx, n, py, N(f.b[1]), pd, mat, m, exact, start, po, pu, pc, &bad);
    frei(&f);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) bad);
}

/* slc_idx_money_market(i, day, spread, basis, start, out) -> bad */
static PyObject *slc_idx_money_market(PyObject *self, PyObject *args)
{
    PyObject *i, *day, *out;
    double spread, basis, start, *pi, *pd, *po;
    int st;
    int64_t n, bad = 0;
    felder f;
    sl_ctx cx;
    (void) self;
    f.k = 0;
    if (!PyArg_ParseTuple(args, "OOdddO", &i, &day, &spread, &basis, &start, &out)) return NULL;
    if (feld(&f, i, 0, -1, 0, "i (float64)", &pi) < 0) return NULL;
    n = N(f.b[0]);
    if (feld(&f, day, 0, n, 0, "day (float64)", &pd) < 0 || feld(&f, out, 1, n, 0, "out (float64)", &po) < 0) return NULL;
    ctx_init(&cx);
    st = sl_idx_money_market(&cx, n, pi, N(f.b[1]), pd, spread, basis, start, po, &bad);
    frei(&f);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) bad);
}

/* slc_idx_hedged(x, id, ifr, day, cost, basis, start|None, out) */
static PyObject *slc_idx_hedged(PyObject *self, PyObject *args)
{
    PyObject *x, *id, *ifr, *day, *so, *out;
    double cost, basis, start, *px, *pi, *pf, *pd, *po;
    int hs, st;
    int64_t n;
    felder f;
    sl_ctx cx;
    (void) self;
    f.k = 0;
    if (!PyArg_ParseTuple(args, "OOOOddOO", &x, &id, &ifr, &day, &cost, &basis, &so, &out)) return NULL;
    if (start_(so, &hs, &start) < 0) return NULL;
    if (feld(&f, x, 0, -1, 0, "x (float64)", &px) < 0) return NULL;
    n = N(f.b[0]);
    if (feld(&f, id, 0, n, 0, "id (float64)", &pi) < 0 || feld(&f, ifr, 0, n, 0, "ifr (float64)", &pf) < 0 ||
        feld(&f, day, 0, n, 0, "day (float64)", &pd) < 0 || feld(&f, out, 1, n, 0, "out (float64)", &po) < 0)
        return NULL;
    ctx_init(&cx);
    st = sl_idx_hedged(&cx, n, px, N(f.b[1]), pi, N(f.b[2]), pf, N(f.b[3]), pd, cost, basis, hs, start, po);
    frei(&f);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_idx_total_return(p, D|None, y|None, withholding, day|None, start|None, out) */
static PyObject *slc_idx_total_return(PyObject *self, PyObject *args)
{
    PyObject *p, *D, *y, *day, *so, *out;
    double w, start, *pp, *pD, *py, *pd, *po;
    int hs, st;
    int64_t n, ny;
    felder f;
    sl_ctx cx;
    (void) self;
    f.k = 0;
    if (!PyArg_ParseTuple(args, "OOOdOOO", &p, &D, &y, &w, &day, &so, &out)) return NULL;
    if (start_(so, &hs, &start) < 0) return NULL;
    if (feld(&f, p, 0, -1, 0, "p (float64)", &pp) < 0) return NULL;
    n = N(f.b[0]);
    if (feld(&f, D, 0, n, 1, "D (float64)", &pD) < 0 || feld(&f, y, 0, -1, 1, "y (float64)", &py) < 0) return NULL;
    ny = py ? N(f.b[2]) : 0;
    if (feld(&f, day, 0, n, 1, "day (float64)", &pd) < 0 || feld(&f, out, 1, n, 0, "out (float64)", &po) < 0) return NULL;
    ctx_init(&cx);
    st = sl_idx_total_return(&cx, n, pp, N(f.b[1]), pD, ny, py, w, N(f.b[3]), pd, hs, start, po);
    frei(&f);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}

#undef N

extern "C" {

PyMethodDef simlev_ext_idx_methods[] = {
    {"slc_idx_bond", slc_idx_bond, METH_VARARGS, "slc_idx_bond(y, day, maturity, m, exact, start, out, dur, cvx) -> bad"},
    {"slc_idx_money_market", slc_idx_money_market, METH_VARARGS,
     "slc_idx_money_market(i, day, spread, basis, start, out) -> bad"},
    {"slc_idx_hedged", slc_idx_hedged, METH_VARARGS, "slc_idx_hedged(x, id, ifr, day, cost, basis, start, out)"},
    {"slc_idx_total_return", slc_idx_total_return, METH_VARARGS,
     "slc_idx_total_return(p, D, y, withholding, day, start, out)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

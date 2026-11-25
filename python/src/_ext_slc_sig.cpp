/*
 * src/_ext_slc_sig.cpp -- Huellen der Signal-Bausteine (seit 1.6.7; core/slc_sig.h)
 *
 * _sig_out und die Bedingungen der signal_* (simlev/signals.py: slc_sig_run, slc_sig_signal), signal_state
 * (simlev/tactical.py: slc_sig_state) und signal_combine (slc_sig_combine). Masken und Ergebnisse als bool-Felder,
 * Ausgaben in vom Aufrufer angelegte numpy-Felder; Matrizen als C-Felder (Spalten, Zeilen) = spaltenweise. Die
 * Python-Seite prueft die Eingaben und baut die Ergebnisobjekte. Gegenstuecke: r/src/sig_r.cpp, julia/src/slib_sig.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "core/slc_sig.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static inline int fbuf(PyObject *o, Py_buffer *v, int opt, const char *what)
{ return hull_buf(o, v, 0, 8, "d", -1, what, opt); }
static inline int bbuf(PyObject *o, Py_buffer *v, int w, int opt, const char *what)
{ return hull_buf(o, v, w, 1, "?", -1, what, opt); }

static PyObject *fehler(const char *what)
{
    PyErr_Format(PyExc_TypeError, "interner Fehler: %s", what);
    return NULL;
}

/* bool-Feld -> int (0/1) in neuem Speicher; *m = Zahl der wahren Werte */
static int *ints(const Py_buffer *v, int64_t *m)
{
    int64_t i, n = N(*v);
    int *r = (int *) malloc(sizeof(int) * (size_t) (n + 1));
    if (!r) return NULL;
    *m = 0;
    for (i = 0; i < n; i++) { r[i] = ((const unsigned char *) v->buf)[i] != 0; *m += r[i]; }
    return r;
}

static void aus_bool(const int *s, Py_buffer *v)
{
    int64_t i, n = N(*v);
    for (i = 0; i < n; i++) ((unsigned char *) v->buf)[i] = (unsigned char) (s[i] != 0);
}

/* Abschluss mit Maske (bool, n oder None) und den Bedingungen bc/sc (int, m) in buy/sell (bool, n) */
static PyObject *abschluss(sl_ctx *cx, int st, Py_buffer *bh, int64_t m, int *bc, int *sc, long long lag, double tol,
                           Py_buffer *bb, Py_buffer *bs)
{
    int64_t n = N(*bb), mh = m;
    int *h = NULL, *ob = NULL;
    if (st == SL_OK && bh->obj) {
        h = ints(bh, &mh);
        if (!h) { PyErr_NoMemory(); return NULL; }
        if (N(*bh) != n) { free(h); return fehler("sig: Maske hat die falsche Laenge"); }
    }
    if (st == SL_OK) {
        ob = (int *) malloc(sizeof(int) * (size_t) (2 * n + 1));
        if (!ob) { free(h); PyErr_NoMemory(); return NULL; }
        st = sl_sig_run(cx, n, h, m, bc, sc, (int64_t) lag, tol, ob, ob + n);
        if (st == SL_OK) { aus_bool(ob, bb); aus_bool(ob + n, bs); }
    }
    free(h); free(ob);
    if (finish(cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_run(handel bool|None, bc bool (m), sc bool (m), lag, tol, buy bool (n), sell bool (n)) */
static PyObject *slc_sig_run(PyObject *self, PyObject *args)
{
    PyObject *handel, *bc, *sc, *buy, *sell, *r;
    long long lag;
    double tol;
    Py_buffer bh, b1, b2, bb, bs;
    int64_t m, k;
    int *c1, *c2;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOLdOO", &handel, &bc, &sc, &lag, &tol, &buy, &sell)) return NULL;
    if (bbuf(handel, &bh, 0, 1, "handel (bool)") < 0) return NULL;
    if (bbuf(bc, &b1, 0, 0, "bc (bool)") < 0) { rel(&bh); return NULL; }
    if (bbuf(sc, &b2, 0, 0, "sc (bool)") < 0) { rel(&bh); rel(&b1); return NULL; }
    if (bbuf(buy, &bb, 1, 0, "buy (bool)") < 0) { rel(&bh); rel(&b1); rel(&b2); return NULL; }
    if (bbuf(sell, &bs, 1, 0, "sell (bool)") < 0) { rel(&bh); rel(&b1); rel(&b2); rel(&bb); return NULL; }
    m = N(b1);
    if (N(b2) != m || N(bs) != N(bb)) r = fehler("sig_run: Laengen");
    else {
        c1 = ints(&b1, &k); c2 = ints(&b2, &k);
        if (!c1 || !c2) { free(c1); free(c2); r = PyErr_NoMemory(); }
        else {
            ctx_init(&cx);
            r = abschluss(&cx, SL_OK, &bh, m, c1, c2, lag, tol, &bb, &bs);
            free(c1); free(c2);
        }
    }
    rel(&bh); rel(&b1); rel(&b2); rel(&bb); rel(&bs);
    return r;
}

/* slc_sig_signal(art, handel bool|None, x float64 (m), y float64 (m)|None, par float64, lag, tol, buy int32 (n),
 * sell int32 (n)); Ergebnis 0/1 */
static PyObject *slc_sig_signal(PyObject *self, PyObject *args)
{
    PyObject *handel, *x, *y, *par, *buy, *sell;
    int art, st;
    long long lag;
    double tol;
    Py_buffer bh, bx, by, bp, bb, bs;
    int64_t n, m, mh = 0;
    int *h = NULL;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOOOLdOO", &art, &handel, &x, &y, &par, &lag, &tol, &buy, &sell)) return NULL;
    if (bbuf(handel, &bh, 0, 1, "handel (bool)") < 0) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) { rel(&bh); return NULL; }
    if (fbuf(y, &by, 1, "y (float64)") < 0) { rel(&bh); rel(&bx); return NULL; }
    if (fbuf(par, &bp, 0, "par (float64)") < 0) { rel(&bh); rel(&bx); rel(&by); return NULL; }
    if (hull_buf(buy, &bb, 1, 4, "il", -1, "buy (int32)", 0) < 0) { rel(&bh); rel(&bx); rel(&by); rel(&bp); return NULL; }
    if (hull_buf(sell, &bs, 1, 4, "il", -1, "sell (int32)", 0) < 0) {
        rel(&bh); rel(&bx); rel(&by); rel(&bp); rel(&bb); return NULL;
    }
    n = N(bb); m = N(bx);
    st = -1;
    if (N(bs) != n || (by.obj && N(by) != m) || (bh.obj && N(bh) != n) || (!bh.obj && n != m)) fehler("sig_signal: Laengen");
    else if (bh.obj && !(h = ints(&bh, &mh))) PyErr_NoMemory();
    else {
        ctx_init(&cx);
        st = sl_sig_signal(&cx, art, n, h, m, (const double *) bx.buf, by.obj ? (const double *) by.buf : NULL,
                           (int) N(bp), (const double *) bp.buf, (int64_t) lag, tol, (int *) bb.buf, (int *) bs.buf);
    }
    free(h);
    rel(&bh); rel(&bx); rel(&by); rel(&bp); rel(&bb); rel(&bs);
    if (st == -1) return NULL;
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_state(buy float64 (n), sell float64 (n), initial, out bool (n)) */
static PyObject *slc_sig_state(PyObject *self, PyObject *args)
{
    PyObject *buy, *sell, *out;
    int initial, st = -1;
    Py_buffer b1, b2, bo;
    int *o = NULL;
    int64_t n;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpO", &buy, &sell, &initial, &out)) return NULL;
    if (fbuf(buy, &b1, 0, "buy (float64)") < 0) return NULL;
    if (fbuf(sell, &b2, 0, "sell (float64)") < 0) { rel(&b1); return NULL; }
    if (bbuf(out, &bo, 1, 0, "out (bool)") < 0) { rel(&b1); rel(&b2); return NULL; }
    n = N(b1);
    if (N(b2) != n || N(bo) != n) fehler("sig_state: Laengen");
    else if (!(o = (int *) malloc(sizeof(int) * (size_t) (n + 1)))) PyErr_NoMemory();
    else {
        ctx_init(&cx);
        st = sl_sig_state(&cx, n, (const double *) b1.buf, (const double *) b2.buf, initial, o);
        if (st == SL_OK) aus_bool(o, &bo);
    }
    free(o);
    rel(&b1); rel(&b2); rel(&bo);
    if (st == -1) return NULL;
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_combine(V float64 (k, n), alle, out int32 (n)) -> True, wenn ein Wert von V fehlt */
static PyObject *slc_sig_combine(PyObject *self, PyObject *args)
{
    PyObject *V, *out;
    int alle, st, mit_na = 0, quelle = 0;
    Py_ssize_t k;
    Py_buffer bv, bo;
    int64_t n;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnpO", &V, &k, &alle, &out)) return NULL;
    if (fbuf(V, &bv, 0, "V (float64)") < 0) return NULL;
    if (hull_buf(out, &bo, 1, 4, "il", -1, "out (int32)", 0) < 0) { rel(&bv); return NULL; }
    n = N(bo);
    if (k < 1 || k > 1000000 || N(bv) != n * (int64_t) k) { rel(&bv); rel(&bo); return fehler("sig_combine: Laengen"); }
    ctx_init(&cx);
    st = sl_sig_combine(&cx, n, (int) k, (const double *) bv.buf, alle, NULL, 0, (int *) bo.buf, &mit_na, &quelle);
    rel(&bv); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(mit_na);
}

PyMethodDef simlev_ext_slc_sig_methods[] = {
    {"slc_sig_run", slc_sig_run, METH_VARARGS, "slc_sig_run(handel, bc, sc, lag, tol, buy, sell)"},
    {"slc_sig_signal", slc_sig_signal, METH_VARARGS, "slc_sig_signal(art, handel, x, y, par, lag, tol, buy, sell)"},
    {"slc_sig_state", slc_sig_state, METH_VARARGS, "slc_sig_state(buy, sell, initial, out)"},
    {"slc_sig_combine", slc_sig_combine, METH_VARARGS, "slc_sig_combine(V, k, alle, out) -> mit_na"},
    {NULL, NULL, 0, NULL}
};

}

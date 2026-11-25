/*
 * src/_ext_slc_ana.cpp -- Huellen der Signal-Analyse und der Periodenrenditen (seit 1.6.7; core/slc_ana.h)
 *
 * signal_analysis und _poly_lm (simlev/analysis_tests.py), _of_returns_np (simlev/overfitting.py). Felder als float64
 * (Matrizen in Spaltenfolge), int32, int64 bzw. uint8; Ausgaben in vom Aufrufer angelegte numpy-Felder. Stichtage:
 * erst ohne Felder zaehlen (None), dann fuellen. Die Python-Seite prueft die Eingaben und setzt Namen und Texte.
 * Gegenstuecke: r/src/ana_r.cpp, julia/src/slib_ana.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_ana.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

/* slc_ana_forward(px, horizon, step, t0 int32 | None, fwd | None) -> (m, n_inf); ohne t0 nur zaehlen */
static PyObject *slc_ana_forward(PyObject *self, PyObject *args)
{
    PyObject *p, *t, *f;
    long long h, s;
    Py_buffer vp = {}, vt = {}, vf = {};
    int64_t m = 0, ni = 0;
    int st;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOO", &p, &h, &s, &t, &f)) return NULL;
    if (DBUF(p, &vp, 0, -1, "px") < 0) return NULL;
    const int voll = t != Py_None;
    if (voll) {
        if (IBUF(t, &vt, 1, -1, "t0") < 0) { rel(&vp); return NULL; }
        if (DBUF(f, &vf, 1, vt.len / 4, "fwd") < 0) { rel(&vp); rel(&vt); return NULL; }
    }
    ctx_init(&cx);
    st = sl_ana_forward(&cx, vp.len / 8, (const double *) vp.buf, h, s, &m, voll ? (int32_t *) vt.buf : NULL,
                        voll ? (double *) vf.buf : NULL, &ni);
    if (st == SL_OK && voll && m != vt.len / 4) st = sl_fail(&cx, SL_EARG, "interner Fehler: ana_forward t0");
    rel(&vp); rel(&vt); rel(&vf);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LL)", (long long) m, (long long) ni);
}

/* slc_ana_bins(sig, fwd, code int32, nlev, horizon, step, day, ppy, regel, tab (10 x nlev), used uint8, overall (6),
 * spread (3), n_nan int64 (3)) -> verfahren */
static PyObject *slc_ana_bins(PyObject *self, PyObject *args)
{
    PyObject *o[4], *d, *out[5];
    int nlev, regel, st, k, verf = 0;
    long long h, s;
    double ppy;
    Py_buffer vi[4] = {}, vd = {}, vo[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOiLLOdiOOOOO", &o[0], &o[1], &o[2], &nlev, &h, &s, &d, &ppy, &regel, &out[0], &out[1],
                          &out[2], &out[3], &out[4])) return NULL;
    if (DBUF(o[0], &vi[0], 0, -1, "sig") < 0) return NULL;
    const Py_ssize_t n = vi[0].len / 8;
    int r = DBUF(o[1], &vi[1], 0, n, "fwd");
    if (r == 0) r = IBUF(o[2], &vi[2], 0, n, "code");
    if (r == 0) r = DBUF(d, &vd, 0, -1, "day");
    if (r == 0) r = DBUF(out[0], &vo[0], 1, (Py_ssize_t) 10 * nlev, "tab");
    if (r == 0) r = BBUF(out[1], &vo[1], 1, nlev, "used");
    if (r == 0) r = DBUF(out[2], &vo[2], 1, 6, "overall");
    if (r == 0) r = DBUF(out[3], &vo[3], 1, 3, "spread");
    if (r == 0) r = LBUF(out[4], &vo[4], 1, 3, "n_nan");
    if (r < 0) { for (k = 0; k < 3; k++) rel(&vi[k]); rel(&vd); for (k = 0; k < 5; k++) rel(&vo[k]); return NULL; }
    ctx_init(&cx);
    st = sl_ana_bins(&cx, n, (const double *) vi[0].buf, (const double *) vi[1].buf, (const int32_t *) vi[2].buf, nlev,
                     h, s, vd.len / 8, (const double *) vd.buf, ppy, regel, (double *) vo[0].buf,
                     (unsigned char *) vo[1].buf, (double *) vo[2].buf, (double *) vo[3].buf, &verf,
                     (int64_t *) vo[4].buf);
    for (k = 0; k < 3; k++) rel(&vi[k]);
    rel(&vd);
    for (k = 0; k < 5; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(verf);
}

/* slc_ana_group_mean(x, g1 int32, n1, g2 int32, n2, mean (n2 x n1), cnt int64 (n2 x n1)) */
static PyObject *slc_ana_group_mean(PyObject *self, PyObject *args)
{
    PyObject *x, *a, *b, *m, *c;
    int n1, n2, st, r;
    Py_buffer vx = {}, va = {}, vb = {}, vm = {}, vc = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOiOO", &x, &a, &n1, &b, &n2, &m, &c)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    r = IBUF(a, &va, 0, n, "g1");
    if (r == 0) r = IBUF(b, &vb, 0, n, "g2");
    if (r == 0) r = DBUF(m, &vm, 1, (Py_ssize_t) n1 * n2, "mean");
    if (r == 0) r = LBUF(c, &vc, 1, (Py_ssize_t) n1 * n2, "cnt");
    if (r < 0) { rel(&vx); rel(&va); rel(&vb); rel(&vm); rel(&vc); return NULL; }
    ctx_init(&cx);
    st = sl_ana_group_mean(&cx, n, (const double *) vx.buf, (const int32_t *) va.buf, n1, (const int32_t *) vb.buf, n2,
                           (double *) vm.buf, (int64_t *) vc.buf);
    rel(&vx); rel(&va); rel(&vb); rel(&vm); rel(&vc);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ana_polyfit(x, y, degree, coef (degree + 1), fitted (n), basis (2)) -> (r2, rank, grad) */
static PyObject *slc_ana_polyfit(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *c, *f, *b;
    int degree, st, r, rk = 0, gr = 0;
    double r2 = 0;
    Py_buffer vx = {}, vy = {}, vc = {}, vf = {}, vb = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOO", &x, &y, &degree, &c, &f, &b)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    r = DBUF(y, &vy, 0, n, "y");
    if (r == 0) r = DBUF(c, &vc, 1, (Py_ssize_t) degree + 1, "coef");
    if (r == 0) r = DBUF(f, &vf, 1, n, "fitted");
    if (r == 0) r = DBUF(b, &vb, 1, 2, "basis");
    if (r < 0) { rel(&vx); rel(&vy); rel(&vc); rel(&vf); rel(&vb); return NULL; }
    ctx_init(&cx);
    st = sl_ana_polyfit(&cx, n, (const double *) vx.buf, (const double *) vy.buf, degree, (double *) vc.buf,
                        (double *) vf.buf, (double *) vb.buf, &r2, &rk, &gr);
    rel(&vx); rel(&vy); rel(&vc); rel(&vf); rel(&vb);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dii)", r2, rk, gr);
}

/* slc_ana_period_returns(R (N x n, Spalte je Zeile), n, last int64 (G), out (N x G)) */
static PyObject *slc_ana_period_returns(PyObject *self, PyObject *args)
{
    PyObject *R, *l, *o;
    long long n;
    int st, r;
    Py_buffer vR = {}, vl = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLOO", &R, &n, &l, &o)) return NULL;
    if (DBUF(R, &vR, 0, -1, "R") < 0) return NULL;
    r = LBUF(l, &vl, 0, -1, "last");
    if (r == 0 && (n < 0 || (n > 0 && (vR.len / 8) % n != 0))) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: R hat die falsche Laenge"); r = -1;
    }
    const Py_ssize_t N = n > 0 ? (vR.len / 8) / n : 0, G = vl.len / 8;
    if (r == 0) r = DBUF(o, &vo, 1, N * G, "out");
    if (r < 0) { rel(&vR); rel(&vl); rel(&vo); return NULL; }
    ctx_init(&cx);
    st = sl_ana_period_returns(&cx, n, N, (const double *) vR.buf, G, (const int64_t *) vl.buf, (double *) vo.buf);
    rel(&vR); rel(&vl); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

PyMethodDef simlev_ext_slc_ana_methods[] = {
    {"slc_ana_forward", slc_ana_forward, METH_VARARGS, "slc_ana_forward(px, horizon, step, t0, fwd) -> (m, n_inf)"},
    {"slc_ana_bins", slc_ana_bins, METH_VARARGS, "slc_ana_bins(sig, fwd, code, nlev, horizon, step, day, ppy, regel, tab, used, overall, spread, n_nan) -> verfahren"},
    {"slc_ana_group_mean", slc_ana_group_mean, METH_VARARGS, "slc_ana_group_mean(x, g1, n1, g2, n2, mean, cnt)"},
    {"slc_ana_polyfit", slc_ana_polyfit, METH_VARARGS, "slc_ana_polyfit(x, y, degree, coef, fitted, basis) -> (r2, rank)"},
    {"slc_ana_period_returns", slc_ana_period_returns, METH_VARARGS, "slc_ana_period_returns(R, n, last, out)"},
    {NULL, NULL, 0, NULL}};

}  /* extern "C" */

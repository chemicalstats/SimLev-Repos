/*
 * src/_ext_slc_pf.cpp -- Huellen der Portfolio-Schaetzer (seit 1.6.7; core/slc_pf.h)
 *
 * _opt_cov, _risk_parity, _hrp und die Masken von portfolio_cpcv (simlev/optimize.py ueber simlev/_optimize_core.py).
 * Matrizen als float64-Felder in Spaltenfolge, Ausgaben in vom Aufrufer angelegte numpy-Felder. Die Python-Seite prueft
 * die Eingaben, setzt Namen und Meldungen aus den Codes. Gegenstuecke: r/src/pf_r.cpp, julia/src/slib_pf.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_pf.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)

/* slc_pf_cov(R, T, N, type, scale, S) -> (code, [Warnstellen], Text bei code 4) */
static PyObject *slc_pf_cov(PyObject *self, PyObject *args)
{
    PyObject *R, *S, *wl;
    Py_ssize_t T, N;
    int type, code = 0, w[16], nw = 0, st;
    double scale;
    Py_buffer vr = {}, vs = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnidO", &R, &T, &N, &type, &scale, &S)) return NULL;
    if (DBUF(R, &vr, 0, T * N, "R") < 0) return NULL;
    if (DBUF(S, &vs, 1, N * N, "S") < 0) { rel(&vr); return NULL; }
    ctx_init(&cx);
    st = sl_pf_cov(&cx, T, N, (const double *) vr.buf, type, scale, (double *) vs.buf, &code, w, 16, &nw);
    rel(&vr); rel(&vs);
    if (finish(&cx, st) < 0) return NULL;
    if (nw > 16) nw = 16;
    wl = PyList_New(nw);
    if (!wl) return NULL;
    for (int i = 0; i < nw; i++) PyList_SET_ITEM(wl, i, PyLong_FromLong(w[i]));
    return Py_BuildValue("(iNs)", code, wl, code == 4 ? cx.msg : "");
}

/* slc_pf_risk_parity(S, b, w) -> (code, sqrt-Warnung, Zahl der log-Warnungen, Text bei code 4) */
static PyObject *slc_pf_risk_parity(PyObject *self, PyObject *args)
{
    PyObject *S, *b, *w;
    int code = 0, st;
    int64_t nw[2] = {0, 0};
    Py_ssize_t N;
    Py_buffer vs = {}, vb = {}, vw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &S, &b, &w)) return NULL;
    if (DBUF(b, &vb, 0, -1, "b") < 0) return NULL;
    N = vb.len / 8;
    if (DBUF(S, &vs, 0, N * N, "S") < 0) { rel(&vb); return NULL; }
    if (DBUF(w, &vw, 1, N, "w") < 0) { rel(&vb); rel(&vs); return NULL; }
    ctx_init(&cx);
    st = sl_pf_risk_parity(&cx, (int) N, (const double *) vs.buf, (const double *) vb.buf, (double *) vw.buf, &code, nw);
    rel(&vb); rel(&vs); rel(&vw);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iLLs)", code, (long long) nw[0], (long long) nw[1], code == 4 ? cx.msg : "");
}

/* slc_pf_hrp(S, w) -> (cov2cor-Warnung, code) */
static PyObject *slc_pf_hrp(PyObject *self, PyObject *args)
{
    PyObject *S, *w;
    int nwarn = 0, code = 0, st;
    Py_ssize_t N;
    Py_buffer vs = {}, vw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &S, &w)) return NULL;
    if (DBUF(w, &vw, 1, -1, "w") < 0) return NULL;
    N = vw.len / 8;
    if (DBUF(S, &vs, 0, N * N, "S") < 0) { rel(&vw); return NULL; }
    ctx_init(&cx);
    st = sl_pf_hrp(&cx, (int) N, (const double *) vs.buf, (double *) vw.buf, &nwarn, &code);
    rel(&vs); rel(&vw);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(ii)", nwarn, code);
}

/* slc_pf_cpcv_masks(grp int32, combo int32, purge, embargo, test uint8, train uint8) -> None */
static PyObject *slc_pf_cpcv_masks(PyObject *self, PyObject *args)
{
    PyObject *g, *c, *te, *tr;
    long long purge, embargo;
    int st;
    Py_ssize_t T;
    Py_buffer vg = {}, vc = {}, vte = {}, vtr = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLLOO", &g, &c, &purge, &embargo, &te, &tr)) return NULL;
    if (hull_buf(g, &vg, 0, 4, "il", -1, "grp", 0) < 0) return NULL;
    T = vg.len / 4;
    if (hull_buf(c, &vc, 0, 4, "il", -1, "combo", 0) < 0) { rel(&vg); return NULL; }
    if (hull_buf(te, &vte, 1, 1, "B?", T, "test", 0) < 0) { rel(&vg); rel(&vc); return NULL; }
    if (hull_buf(tr, &vtr, 1, 1, "B?", T, "train", 0) < 0) { rel(&vg); rel(&vc); rel(&vte); return NULL; }
    ctx_init(&cx);
    st = sl_pf_cpcv_masks(&cx, T, (const int32_t *) vg.buf, (int) (vc.len / 4), (const int32_t *) vc.buf, purge, embargo,
                          (unsigned char *) vte.buf, (unsigned char *) vtr.buf);
    rel(&vg); rel(&vc); rel(&vte); rel(&vtr);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

PyMethodDef simlev_ext_slc_pf_methods[] = {
    {"slc_pf_cov", slc_pf_cov, METH_VARARGS, "slc_pf_cov(R, T, N, type, scale, S) -> (code, warn, msg): Kovarianzschaetzer"},
    {"slc_pf_risk_parity", slc_pf_risk_parity, METH_VARARGS, "slc_pf_risk_parity(S, b, w) -> (code, nsqrt, nlog, msg)"},
    {"slc_pf_hrp", slc_pf_hrp, METH_VARARGS, "slc_pf_hrp(S, w) -> (warn, code): Hierarchical Risk Parity"},
    {"slc_pf_cpcv_masks", slc_pf_cpcv_masks, METH_VARARGS, "slc_pf_cpcv_masks(grp, combo, purge, embargo, test, train)"},
    {NULL, NULL, 0, NULL}};

}  /* extern "C" */

/*
 * src/_ext_slc_ps.cpp -- Huellen der Parametersuche (seit 1.6.7; core/slc_ps.h)
 *
 * Rasterwerte (_ps_levels), Abbildung (_ps_map), Ziehung des Versuchsplans (_ps_design) und Nachbarschaften
 * (_ps_neighbours) in simlev/param_search.py. Felder als float64 (Matrizen in Spaltenfolge: C-Felder (Spalten, Zeilen)),
 * int32 bzw. int64; Ausgaben in vom Aufrufer angelegte numpy-Felder. Die Python-Seite prueft die Eingaben und bildet
 * Stufen und Faktorcodes. Gegenstuecke: r/src/ps_r.cpp, julia/src/slib_ps.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_ps.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)

/* Zufallszustand (32 Byte, beschreibbar) lesen; zurueckgeschrieben nur bei Erfolg */
static int ps_state(PyObject *o, Py_buffer *v, sl_rng *r)
{
    if (PyObject_GetBuffer(o, v, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return -1;
    if (v->len != 32) {
        PyBuffer_Release(v);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben");
        return -1;
    }
    memcpy(r->s, v->buf, 32);
    return 0;
}

/* slc_ps_levels(lower, upper, step, n, kind, integer, typ, out | None) -> (nout, rint) */
static PyObject *slc_ps_levels(PyObject *self, PyObject *args)
{
    PyObject *o;
    double lo, hi, sp;
    long long n;
    int kind, integer, typ, rint = 0, st;
    int64_t cnt = 0;
    Py_buffer vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "dddLiiiO", &lo, &hi, &sp, &n, &kind, &integer, &typ, &o)) return NULL;
    if (hull_buf(o, &vo, 1, 8, "d", -1, "out", 1) < 0) return NULL;
    if (o != Py_None) cnt = (int64_t) (vo.len / 8);
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, (int64_t) n, kind, integer, typ, 0, o == Py_None ? NULL : (double *) vo.buf,
                      &cnt, &rint);
    rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) cnt, rint);
}

/* slc_ps_map(u, kind, L, lower, upper, integer, out) */
static PyObject *slc_ps_map(PyObject *self, PyObject *args)
{
    PyObject *u, *o;
    long long L;
    double lo, hi;
    int kind, integer, st;
    Py_buffer vu = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiLddiO", &u, &kind, &L, &lo, &hi, &integer, &o)) return NULL;
    if (DBUF(u, &vu, 0, -1, "u") < 0) return NULL;
    const Py_ssize_t m = vu.len / 8;
    if (DBUF(o, &vo, 1, m, "out") < 0) { rel(&vu); return NULL; }
    ctx_init(&cx);
    /* Regel 1 seit 1.6.7: ganzzahlige Dimensionen gleichmäßig */
    st = sl_ps_map(&cx, (int64_t) m, (const double *) vu.buf, kind, (int64_t) L, lo, hi, integer, 1, (double *) vo.buf);
    rel(&vu); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_lhs(state, m, p, lhs, U (p, m)) */
static PyObject *slc_ps_lhs(PyObject *self, PyObject *args)
{
    PyObject *s, *o;
    long long m;
    int p, lhs, st;
    Py_buffer vs = {}, vo = {};
    sl_rng r;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLipO", &s, &m, &p, &lhs, &o)) return NULL;
    if (m < 0 || p < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_lhs: Abmessungen"); return NULL; }
    if (ps_state(s, &vs, &r) < 0) return NULL;
    if (DBUF(o, &vo, 1, (Py_ssize_t) (m * p), "U") < 0) { rel(&vs); return NULL; }
    ctx_init(&cx);
    st = sl_ps_lhs(&cx, &r, (int64_t) m, p, lhs, (double *) vo.buf);
    if (st == SL_OK) memcpy(vs.buf, r.s, 32);
    rel(&vs); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_nb_grid(L int32 (d, n), nl int64 (d), radius, ptr int64 (n + 1), idx int32 | None) */
static PyObject *slc_ps_nb_grid(PyObject *self, PyObject *args)
{
    PyObject *L, *nl, *ptr, *idx;
    double radius;
    long long n;
    int d, st;
    Py_buffer vl = {}, vn = {}, vp = {}, vi = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOdOO", &L, &n, &d, &nl, &radius, &ptr, &idx)) return NULL;
    if (n < 0 || d < 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_nb_grid: Abmessungen"); return NULL; }
    if (hull_buf(L, &vl, 0, 4, "il", (Py_ssize_t) (n * d), "L", 0) < 0) return NULL;
    if (hull_buf(nl, &vn, 0, 8, "lq", d, "nl", 0) < 0) { rel(&vl); return NULL; }
    if (hull_buf(ptr, &vp, 1, 8, "lq", (Py_ssize_t) n + 1, "ptr", 0) < 0) { rel(&vl); rel(&vn); return NULL; }
    if (hull_buf(idx, &vi, 1, 4, "il", -1, "idx", 1) < 0) { rel(&vl); rel(&vn); rel(&vp); return NULL; }
    ctx_init(&cx);
    st = sl_ps_neighbours_grid(&cx, (int64_t) n, d, (const int32_t *) vl.buf, (const int64_t *) vn.buf, radius,
                               (int64_t *) vp.buf, idx == Py_None ? NULL : (int32_t *) vi.buf);
    rel(&vl); rel(&vn); rel(&vp); rel(&vi);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_nb_knn(X float64 (p, n), k, idx int32 (n * min(k, n))) */
static PyObject *slc_ps_nb_knn(PyObject *self, PyObject *args)
{
    PyObject *X, *idx;
    double k;
    long long n;
    int p, st;
    Py_buffer vx = {}, vi = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLidO", &X, &n, &p, &k, &idx)) return NULL;
    if (n < 0 || p < 1 || !(k >= 1)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_nb_knn: Abmessungen"); return NULL; }
    const long long kk = k < (double) n ? (long long) k : n;
    if (DBUF(X, &vx, 0, (Py_ssize_t) (n * p), "X") < 0) return NULL;
    if (hull_buf(idx, &vi, 1, 4, "il", (Py_ssize_t) (n * kk), "idx", 0) < 0) { rel(&vx); return NULL; }
    ctx_init(&cx);
    st = sl_ps_neighbours_knn(&cx, (int64_t) n, p, (const double *) vx.buf, k, (int32_t *) vi.buf);
    rel(&vx); rel(&vi);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

PyMethodDef simlev_ext_slc_ps_methods[] = {
    {"slc_ps_levels", slc_ps_levels, METH_VARARGS, "slc_ps_levels(lower, upper, step, n, kind, integer, typ, out) -> (nout, rint)"},
    {"slc_ps_map", slc_ps_map, METH_VARARGS, "slc_ps_map(u, kind, L, lower, upper, integer, out)"},
    {"slc_ps_lhs", slc_ps_lhs, METH_VARARGS, "slc_ps_lhs(state, m, p, lhs, U)"},
    {"slc_ps_nb_grid", slc_ps_nb_grid, METH_VARARGS, "slc_ps_nb_grid(L, n, d, nl, radius, ptr, idx)"},
    {"slc_ps_nb_knn", slc_ps_nb_knn, METH_VARARGS, "slc_ps_nb_knn(X, n, p, k, idx)"},
    {NULL, NULL, 0, NULL}};

}  /* extern "C" */

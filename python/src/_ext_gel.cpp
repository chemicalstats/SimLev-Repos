/* python/src/_ext_gel.cpp -- Hüllen des Bereichs GEL im Modul simlev._ext (Methodentabelle simlev_ext_gel_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "core/slc_gel_rbase.h"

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

static PyObject *slc_r_pow1(PyObject *self, PyObject *args)
{
    double x, y;
    (void) self;
    if (!PyArg_ParseTuple(args, "dd", &x, &y)) return NULL;
    return PyFloat_FromDouble(sl_r_pow1_libm(x, y));   /* libm des Systems wie R */
}

/* Elementarfunktionen des Kerns (core/slc_gel_elem.h) elementweise, für die Prüfsumme und die Abnahme
 * (tests/werkzeuge/numerik/): (kind, x, out) mit kind 0 exp, 1 log, 2 log1p, 3 expm1, 4 sin, 5 cos, 6 tan, 7 atan,
 * 8 asin, 9 tanh, 10 log10, 11 log2; zweistellig (kind, x, y, out) mit kind 0 pow, 1 hypot */
static PyObject *slc_elem1(PyObject *self, PyObject *args)
{
    static double (*const F[])(double) = {sl_exp, sl_log, sl_log1p, sl_expm1, sl_sin, sl_cos, sl_tan, sl_atan,
                                          sl_asin, sl_tanh, sl_log10, sl_log2};
    PyObject *x, *o;
    int kind;
    Py_buffer vx = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "iOO", &kind, &x, &o)) return NULL;
    if (kind < 0 || kind >= (int) (sizeof F / sizeof F[0])) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: kind"); return NULL;
    }
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); return NULL; }
    const double *xp = (const double *) vx.buf;
    double *op = (double *) vo.buf;
    for (Py_ssize_t i = 0; i < NITEMS(vx); i++) op[i] = F[kind](xp[i]);
    rel(&vx); rel(&vo);
    Py_RETURN_NONE;
}

static PyObject *slc_elem2(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *o;
    int kind;
    Py_buffer vx = {}, vy = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOO", &kind, &x, &y, &o)) return NULL;
    if (kind < 0 || kind > 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: kind"); return NULL; }
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) { rel(&vx); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); rel(&vy); return NULL; }
    const double *xp = (const double *) vx.buf, *yp = (const double *) vy.buf;
    double *op = (double *) vo.buf;
    for (Py_ssize_t i = 0; i < NITEMS(vx); i++) op[i] = kind == 0 ? sl_pow(xp[i], yp[i]) : sl_hypot(xp[i], yp[i]);
    rel(&vx); rel(&vy); rel(&vo);
    Py_RETURN_NONE;
}

/* eigene Umsetzungen slc_elem_* (core/slc_gel_elem.cpp) unmittelbar, für die Abnahme vor dem Einschalten
 * (tests/werkzeuge/numerik/elem_abnahme.py): Arten wie slc_elem1 und slc_elem2 */
static PyObject *slc_elem_eigen1(PyObject *self, PyObject *args)
{
    static double (*const F[])(double) = {slc_elem_exp, slc_elem_log, slc_elem_log1p, slc_elem_expm1, slc_elem_sin,
                                          slc_elem_cos, slc_elem_tan, slc_elem_atan, slc_elem_asin, slc_elem_tanh,
                                          slc_elem_log10, slc_elem_log2};
    PyObject *x, *o;
    int kind;
    Py_buffer vx = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "iOO", &kind, &x, &o)) return NULL;
    if (kind < 0 || kind >= (int) (sizeof F / sizeof F[0])) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: kind"); return NULL;
    }
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); return NULL; }
    const double *xp = (const double *) vx.buf;
    double *op = (double *) vo.buf;
    for (Py_ssize_t i = 0; i < NITEMS(vx); i++) op[i] = F[kind](xp[i]);
    rel(&vx); rel(&vo);
    Py_RETURN_NONE;
}

static PyObject *slc_elem_eigen2(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *o;
    int kind;
    Py_buffer vx = {}, vy = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOO", &kind, &x, &y, &o)) return NULL;
    if (kind < 0 || kind > 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: kind"); return NULL; }
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) { rel(&vx); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); rel(&vy); return NULL; }
    const double *xp = (const double *) vx.buf, *yp = (const double *) vy.buf;
    double *op = (double *) vo.buf;
    for (Py_ssize_t i = 0; i < NITEMS(vx); i++) op[i] = kind == 0 ? slc_elem_pow(xp[i], yp[i]) : slc_elem_hypot(xp[i], yp[i]);
    rel(&vx); rel(&vy); rel(&vo);
    Py_RETURN_NONE;
}

/* libm elementweise wie R's math1: (kind, x, out) */
static PyObject *slc_r_math1(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    int kind;
    Py_buffer vx = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "iOO", &kind, &x, &o)) return NULL;
    if (kind < SL_R_EXP || kind > SL_R_LOG10) { PyErr_SetString(PyExc_ValueError, "interner Fehler: kind"); return NULL; }
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) { rel(&vx); return NULL; }
    sl_r_math1_libm(kind, NITEMS(vx), (const double *) vx.buf, (double *) vo.buf);   /* libm des Systems wie R */
    rel(&vx); rel(&vo);
    Py_RETURN_NONE;
}

/* weitere long-double-Wege (slc_gnu_rbase_num.cpp), wie Julia */

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gel_methods[] = {
    {"slc_r_pow1", slc_r_pow1, METH_VARARGS, "slc_r_pow1(x, y) -> x ^ y wie R"},
    {"slc_r_math1", slc_r_math1, METH_VARARGS, "slc_r_math1(kind, x, out): exp, log, log1p, expm1, log2, log10 wie R"},
    {"slc_elem1", slc_elem1, METH_VARARGS, "slc_elem1(kind, x, out): Elementarfunktionen des Kerns elementweise"},
    {"slc_elem2", slc_elem2, METH_VARARGS, "slc_elem2(kind, x, y, out): pow (0), hypot (1) des Kerns elementweise"},
    {"slc_elem_eigen1", slc_elem_eigen1, METH_VARARGS, "slc_elem_eigen1(kind, x, out): eigene Umsetzungen slc_elem_* (Arten wie slc_elem1)"},
    {"slc_elem_eigen2", slc_elem_eigen2, METH_VARARGS, "slc_elem_eigen2(kind, x, y, out): eigene Umsetzungen pow (0), hypot (1)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

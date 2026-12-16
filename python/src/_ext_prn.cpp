/* python/src/_ext_prn.cpp -- Hüllen des Bereichs PRN im Modul simlev._ext (Methodentabelle simlev_ext_prn_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gkx_ctx.h"
#include "core/slc_gop_opt.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */

/* double-Puffer (float64, zusammenhaengend); n < 0: Laenge beliebig */
static int dbuf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t n, const char *what)
{
    int flags = PyBUF_C_CONTIGUOUS | PyBUF_FORMAT | (writable ? PyBUF_WRITABLE : 0);
    if (PyObject_GetBuffer(o, v, flags) < 0) return -1;
    if (v->itemsize != 8 || v->format == NULL || v->format[strlen(v->format) - 1] != 'd' ||
        (n >= 0 && v->len / 8 != n)) {
        PyBuffer_Release(v);
        PyErr_Format(PyExc_TypeError, "interner Fehler: %s muss float64 der Laenge %zd sein", what, n);
        return -1;
    }
    return 0;
}

#define NDBL(v) ((v).len / 8)

/* optionaler Puffer (None -> NULL) */
static int obuf(PyObject *o, Py_buffer *v, Py_ssize_t n, const char *what, const double **p)
{
    *p = NULL;
    if (o == Py_None) return 0;
    if (dbuf(o, v, 0, n, what) < 0) return -1;
    *p = (const double *) v->buf;
    return 1;
}

/* Zahl der Parameter (int): Länge eines Felds; über 2147483647 eine Meldung statt stillem Abschneiden */
static int par_n_ok(Py_ssize_t n, const char *fn)
{
    if (n <= 2147483647) return 1;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: n = %zd außerhalb [0, 2147483647]", fn, n);
    return 0;
}

/* seit 1.6.4: maxit/maxfev nur im Bereich von int umwandeln (bis 1.6.3 undefiniert ab 2^31) */
static int ctrl_int_ok(double a, double b)
{
    if (a >= -2147483648.0 && a <= 2147483647.0 && b >= -2147483648.0 && b <= 2147483647.0) return 1;
    PyErr_SetString(PyExc_ValueError, "interner Fehler: maxit/maxfev ausserhalb des Bereichs von int");
    return 0;
}

/* ── Pruefhilfen ── */

/* slc_opt_testfn(id, x, g_out|None) -> f */
static PyObject *slc_opt_testfn(PyObject *self, PyObject *args)
{
    PyObject *ox, *og;
    Py_buffer x, g;
    int id, hg = 0;
    double f;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOO", &id, &ox, &og)) return NULL;
    if (dbuf(ox, &x, 0, -1, "x") < 0) return NULL;
    if (og != Py_None) {
        if (dbuf(og, &g, 1, NDBL(x), "Gradient") < 0) { PyBuffer_Release(&x); return NULL; }
        hg = 1;
    }
    if (!par_n_ok(NDBL(x), "sl_opt_testfn")) { PyBuffer_Release(&x); if (hg) PyBuffer_Release(&g); return NULL; }
    f = sl_opt_testfn(id, (int) NDBL(x), (const double *) x.buf, hg ? (double *) g.buf : NULL);
    PyBuffer_Release(&x);
    if (hg) PyBuffer_Release(&g);
    return PyFloat_FromDouble(f);
}

/* slc_opt_minimize_test(id, method, x_inout, lo|None, hi|None, ctrl-Tupel, parscale|None, use_grad)
 * -> (value, code, iterations, nfev, evaluations) */
static PyObject *slc_opt_minimize_test(PyObject *self, PyObject *args)
{
    PyObject *ox, *olo, *ohi, *ops;
    int id, m, use_grad, rc, hl = 0, hh = 0, hp = 0, code = 0, iter = 0, nfev = 0, ntot = 0;
    double c_maxit, c_maxfev, f = 0.0;
    Py_buffer x, lo, hi, ps;
    const double *plo, *phi, *pps;
    sl_opt_ctrl c;
    sl_ctx cx;
    Py_ssize_t n;
    (void) self;
    sl_opt_ctrl_default(&c, SL_OPT_BFGS);
    if (!PyArg_ParseTuple(args, "iiOOO(dddddd)Op", &id, &m, &ox, &olo, &ohi, &c_maxit, &c_maxfev, &c.reltol,
                          &c.gtol, &c.xtol, &c.fnscale, &ops, &use_grad))
        return NULL;
    if (!ctrl_int_ok(c_maxit, c_maxfev)) return NULL;   /* seit 1.6.4 */
    c.maxit = (int) c_maxit;
    c.maxfev = (int) c_maxfev;
    if (dbuf(ox, &x, 1, -1, "par") < 0) return NULL;
    n = NDBL(x);
    if (!par_n_ok(n, "sl_opt_test_minimize")) { PyBuffer_Release(&x); return NULL; }
    if ((hl = obuf(olo, &lo, n, "lower", &plo)) < 0) goto fail;
    if ((hh = obuf(ohi, &hi, n, "upper", &phi)) < 0) goto fail;
    if ((hp = obuf(ops, &ps, n, "parscale", &pps)) < 0) goto fail;
    c.parscale = pps;
    ctx_init(&cx);
    rc = sl_opt_test_minimize(&cx, id, m, (int) n, (double *) x.buf, hl > 0 ? NDBL(lo) : 0, plo, hh > 0 ? NDBL(hi) : 0,
                              phi, hp > 0 ? NDBL(ps) : 0, &c, use_grad, &f, &code, &iter, &nfev, &ntot);
    PyBuffer_Release(&x);
    if (hl > 0) PyBuffer_Release(&lo);
    if (hh > 0) PyBuffer_Release(&hi);
    if (hp > 0) PyBuffer_Release(&ps);
    if (finish(&cx, rc) < 0) return NULL;
    return Py_BuildValue("(diiii)", f, code, iter, nfev, ntot);
fail:
    PyBuffer_Release(&x);
    if (hl > 0) PyBuffer_Release(&lo);
    if (hh > 0) PyBuffer_Release(&hi);
    return NULL;
}

/* slc_numgrad_test(id, x, lo|None, hi|None, g_out) */
static PyObject *slc_numgrad_test(PyObject *self, PyObject *args)
{
    PyObject *ox, *olo, *ohi, *og;
    Py_buffer x, lo, hi, g;
    const double *plo, *phi;
    int id, rc, hl = 0, hh = 0, cnt = 0;
    sl_ctx cx;
    Py_ssize_t n;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOOO", &id, &ox, &olo, &ohi, &og)) return NULL;
    if (dbuf(ox, &x, 0, -1, "x") < 0) return NULL;
    n = NDBL(x);
    if (!par_n_ok(n, "sl_opt_test_numgrad")) { PyBuffer_Release(&x); return NULL; }
    if (dbuf(og, &g, 1, n, "Gradient") < 0) { PyBuffer_Release(&x); return NULL; }
    if ((hl = obuf(olo, &lo, n, "lower", &plo)) < 0) goto fail;
    if ((hh = obuf(ohi, &hi, n, "upper", &phi)) < 0) goto fail;
    ctx_init(&cx);
    rc = sl_opt_test_numgrad(&cx, id, (int) n, (const double *) x.buf, hl > 0 ? NDBL(lo) : 0, plo,
                             hh > 0 ? NDBL(hi) : 0, phi, (double *) g.buf, &cnt);
    PyBuffer_Release(&x); PyBuffer_Release(&g);
    if (hl > 0) PyBuffer_Release(&lo);
    if (hh > 0) PyBuffer_Release(&hi);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    PyBuffer_Release(&x); PyBuffer_Release(&g);
    if (hl > 0) PyBuffer_Release(&lo);
    return NULL;
}

}  /* extern "C" */

#undef NDBL

extern "C" {

PyMethodDef simlev_ext_prn_methods[] = {
    {"slc_opt_testfn", slc_opt_testfn, METH_VARARGS, "slc_opt_testfn(id, x, g_out_or_None) -> f"},
    {"slc_opt_minimize_test", slc_opt_minimize_test, METH_VARARGS, "slc_opt_minimize_test(id, method, x, lo, hi, ctrl, parscale, use_grad)"},
    {"slc_numgrad_test", slc_numgrad_test, METH_VARARGS, "slc_numgrad_test(id, x, lo, hi, g_out)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_gop.cpp -- Hüllen des Bereichs GOP im Modul simlev._ext (Methodentabelle simlev_ext_gop_methods am Ende, zusammengeführt in _ext.cpp). */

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

static PyObject *slc_opt_wsize(PyObject *self, PyObject *args)
{
    int m, n;
    (void) self;
    if (!PyArg_ParseTuple(args, "ii", &m, &n)) return NULL;
    return PyLong_FromLongLong((long long) sl_opt_wsize(m, n));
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

/* seit 1.6.4: Arbeitsfeld mindestens so lang wie sein Kopf und wie fuer BFGS mit seiner Dimension (wie die
 * R-Huelle check_ws); bis 1.6.3 las sl_opt_dim auch aus zu kurzen Feldern */
static int ws_ok(const Py_buffer *ws, int *n)
{
    const Py_ssize_t len = NDBL(*ws);
    sl_ctx cx;
    *n = -1;
    if (len >= 64) {   /* sl_opt_dim prüft die Länge gegen den Kopf (Fehlertext aus dem Kern) */
        ctx_init(&cx);
        if (finish(&cx, sl_opt_dim(&cx, (int64_t) len, (const double *) ws->buf, n)) < 0) return 0;
    }
    if (len >= 64 && *n >= 1 && len >= sl_opt_wsize(SL_OPT_BFGS, *n))
        return 1;
    PyErr_SetString(PyExc_ValueError, "interner Fehler: Arbeitsfeld des Optimierers ungueltig");
    return 0;
}

/* slc_opt_init(ws, method, x0, lo|None, hi|None, (maxit, maxfev, reltol, gtol, xtol, fnscale),
 *              parscale|None, have_grad) */
static PyObject *slc_opt_init(PyObject *self, PyObject *args)
{
    PyObject *ows, *ox, *olo, *ohi, *ops;
    int m, have_grad, rc, hl = 0, hh = 0, hp = 0;
    double c_maxit, c_maxfev;
    Py_buffer ws, x, lo, hi, ps;
    const double *plo, *phi, *pps;
    sl_opt_ctrl c;
    sl_ctx cx;
    Py_ssize_t n;
    (void) self;
    sl_opt_ctrl_default(&c, SL_OPT_BFGS);
    if (!PyArg_ParseTuple(args, "OiOOO(dddddd)Op", &ows, &m, &ox, &olo, &ohi, &c_maxit, &c_maxfev, &c.reltol,
                          &c.gtol, &c.xtol, &c.fnscale, &ops, &have_grad))
        return NULL;
    if (!ctrl_int_ok(c_maxit, c_maxfev)) return NULL;   /* seit 1.6.4 */
    c.maxit = (int) c_maxit;
    c.maxfev = (int) c_maxfev;
    if (dbuf(ox, &x, 0, -1, "par") < 0) return NULL;
    n = NDBL(x);
    if (!par_n_ok(n, "sl_opt_init")) { PyBuffer_Release(&x); return NULL; }
    if (dbuf(ows, &ws, 1, (Py_ssize_t) sl_opt_wsize(m, (int) n), "Arbeitsfeld") < 0) { PyBuffer_Release(&x); return NULL; }
    if ((hl = obuf(olo, &lo, n, "lower", &plo)) < 0) goto fail;
    if ((hh = obuf(ohi, &hi, n, "upper", &phi)) < 0) goto fail;
    if ((hp = obuf(ops, &ps, n, "parscale", &pps)) < 0) goto fail;
    c.parscale = pps;
    ctx_init(&cx);
    rc = sl_opt_init(&cx, m, (int) n, (const double *) x.buf, hl > 0 ? NDBL(lo) : 0, plo, hh > 0 ? NDBL(hi) : 0, phi,
                     hp > 0 ? NDBL(ps) : 0, &c, have_grad, NDBL(ws), (double *) ws.buf);
    PyBuffer_Release(&x); PyBuffer_Release(&ws);
    if (hl > 0) PyBuffer_Release(&lo);
    if (hh > 0) PyBuffer_Release(&hi);
    if (hp > 0) PyBuffer_Release(&ps);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    PyBuffer_Release(&x); PyBuffer_Release(&ws);
    if (hl > 0) PyBuffer_Release(&lo);
    if (hh > 0) PyBuffer_Release(&hi);
    return NULL;
}

/* slc_opt_ask(ws, x_out) -> need (0 fertig, 1 f, 2 Gradient) */
static PyObject *slc_opt_ask(PyObject *self, PyObject *args)
{
    PyObject *ows, *ox;
    Py_buffer ws, x;
    sl_ctx cx;
    int need, rc, n;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &ows, &ox)) return NULL;
    if (dbuf(ows, &ws, 1, -1, "Arbeitsfeld") < 0) return NULL;
    if (!ws_ok(&ws, &n)) { PyBuffer_Release(&ws); return NULL; }
    if (dbuf(ox, &x, 1, n, "x") < 0) { PyBuffer_Release(&ws); return NULL; }
    ctx_init(&cx);
    rc = sl_opt_ask(&cx, NDBL(ws), (const double *) ws.buf, NDBL(x), (double *) x.buf, &need);
    PyBuffer_Release(&ws); PyBuffer_Release(&x);
    if (finish(&cx, rc) < 0) return NULL;
    return PyLong_FromLong(need);
}

/* slc_opt_tell(ws, f, g|None) */
static PyObject *slc_opt_tell(PyObject *self, PyObject *args)
{
    PyObject *ows, *og;
    double f;
    Py_buffer ws, g;
    const double *pg;
    sl_ctx cx;
    int rc, hg, n;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdO", &ows, &f, &og)) return NULL;
    if (dbuf(ows, &ws, 1, -1, "Arbeitsfeld") < 0) return NULL;
    if (!ws_ok(&ws, &n)) { PyBuffer_Release(&ws); return NULL; }
    if ((hg = obuf(og, &g, n, "Gradient", &pg)) < 0) { PyBuffer_Release(&ws); return NULL; }
    ctx_init(&cx);
    rc = sl_opt_tell(&cx, NDBL(ws), (double *) ws.buf, f, hg > 0 ? NDBL(g) : 0, pg);
    PyBuffer_Release(&ws);
    if (hg > 0) PyBuffer_Release(&g);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_opt_result(ws, x_out) -> (value, code, iterations, nfev, ngev, evaluations, message) */
static PyObject *py_opt_result(PyObject *self, PyObject *args)
{
    PyObject *ows, *ox;
    Py_buffer ws, x;
    double f;
    int code, iter, nfev, ngev, reason, ntot, n, rc = SL_OK;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &ows, &ox)) return NULL;
    if (dbuf(ows, &ws, 0, -1, "Arbeitsfeld") < 0) return NULL;
    if (!ws_ok(&ws, &n)) { PyBuffer_Release(&ws); return NULL; }
    if (dbuf(ox, &x, 1, n, "x") < 0) { PyBuffer_Release(&ws); return NULL; }
    ctx_init(&cx);
    /* Status des Laufs wie bisher nicht ausgewertet; Längenfehler (Meldung in cx) brechen ab */
    (void) sl_opt_result(&cx, NDBL(ws), (const double *) ws.buf, NDBL(x), (double *) x.buf, &f, &code, &iter, &nfev,
                         &ngev);
    if (cx.status == SL_OK) rc = sl_opt_info(&cx, NDBL(ws), (const double *) ws.buf, &reason, &ntot);
    else rc = cx.status;
    PyBuffer_Release(&ws); PyBuffer_Release(&x);
    if (finish(&cx, rc) < 0) return NULL;
    return Py_BuildValue("(diiiiis)", f, code, iter, nfev, ngev, ntot, sl_opt_message(reason));
}

/* ── Pruefhilfen ── */

}  /* extern "C" */

#undef NDBL

#define PY_SSIZE_T_CLEAN

extern "C" {

static inline int buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                      const char *what, int opt)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, opt); }

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

/* Brent fmin: slc_fmin_init(ws, ax, bx, tol); slc_fmin_ask(ws) -> (need, x); slc_fmin_tell(ws, f) */
static double *ws_of(PyObject *o, Py_buffer *b)
{
    if (buf(o, b, 1, 8, "d", "ws (float64)", 0) < 0) return NULL;
    if (N(*b) < SL_FMIN_WS) { rel(b); PyErr_SetString(PyExc_TypeError, "interner Fehler: fmin-Arbeitsfeld zu kurz"); return NULL; }
    return (double *) b->buf;
}
/* C-Namen py_*: slc_fmin_* sind die inneren Kernfunktionen (Python-Namen bleiben slc_*) */
static PyObject *py_fmin_init(PyObject *self, PyObject *args)
{
    PyObject *o;
    double ax, bx, tol, *ws;
    Py_buffer b;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "Oddd", &o, &ax, &bx, &tol) || !(ws = ws_of(o, &b))) return NULL;
    ctx_init(&cx);
    st = sl_fmin_init(&cx, N(b), ws, ax, bx, tol);
    rel(&b);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}
static PyObject *py_fmin_ask(PyObject *self, PyObject *args)
{
    PyObject *o;
    double x = 0.0, *ws;
    int need = 0, st;
    Py_buffer b;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &o) || !(ws = ws_of(o, &b))) return NULL;
    ctx_init(&cx);
    st = sl_fmin_ask(&cx, N(b), ws, &x, &need);
    rel(&b);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(id)", need, x);
}
static PyObject *py_fmin_tell(PyObject *self, PyObject *args)
{
    PyObject *o;
    double f, *ws;
    Py_buffer b;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "Od", &o, &f) || !(ws = ws_of(o, &b))) return NULL;
    ctx_init(&cx);
    st = sl_fmin_tell(&cx, N(b), ws, f);
    rel(&b);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef N

extern "C" {

PyMethodDef simlev_ext_gop_methods[] = {
    {"slc_opt_wsize", slc_opt_wsize, METH_VARARGS, "slc_opt_wsize(method, n) -> Laenge des Arbeitsfelds"},
    {"slc_opt_init", slc_opt_init, METH_VARARGS, "slc_opt_init(ws, method, x0, lo, hi, ctrl, parscale, have_grad)"},
    {"slc_opt_ask", slc_opt_ask, METH_VARARGS, "slc_opt_ask(ws, x_out) -> need"},
    {"slc_opt_tell", slc_opt_tell, METH_VARARGS, "slc_opt_tell(ws, f, g_or_None)"},
    {"slc_opt_result", py_opt_result, METH_VARARGS, "slc_opt_result(ws, x_out) -> (value, code, iter, nfev, ngev, evaluations, message)"},
    {"slc_fmin_init", py_fmin_init, METH_VARARGS, "slc_fmin_init(ws, ax, bx, tol)"},
    {"slc_fmin_ask", py_fmin_ask, METH_VARARGS, "slc_fmin_ask(ws) -> (1, x) oder (0, Ergebnis)"},
    {"slc_fmin_tell", py_fmin_tell, METH_VARARGS, "slc_fmin_tell(ws, f)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_gmo.cpp -- Hüllen des Bereichs GMO im Modul simlev._ext (Methodentabelle simlev_ext_gmo_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_gmo_research.h nur fuer die Rechenart des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_gmo_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gmo_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _gmo_lib_linalg.py)
// ---------------------------------------------------------------------------

namespace {

// gmo_kde_range(x, cut, bw, out): Bereich der Kerndichte min(x) - cut bw, max(x) + cut bw (op 63 Art 13) -> out 2
PyObject* py_gmo_kde_range(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double cut, bw;
    if (!PyArg_ParseTuple(args, "OddO:gmo_kde_range", &ox, &cut, &bw, &oout)) return nullptr;
    const double par[3] = {13, cut, bw};
    return ext::rv_call("gmo_kde_range", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_13(nx, x, 3, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gkx_ctx.h"
#include "core/slc_gla_linalg.h"
#include "core/slc_models.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "d", (len), (what))
#define NITEMS(v) ((v).len / (v).itemsize)

/* ── lineare Algebra ── */

/* ── Matrixprodukt ── */

typedef void (*mm_fn)(int, int, int, const double *, const double *, double *);

/* ── kleinste Quadrate, Logit-IRLS ── */

/* ── Stineman ── */

/* ── Glaettungsspline ── */

/* ── Kerndichte ── */

static PyObject *slc_kde(PyObject *self, PyObject *args)
{
    PyObject *x, *w, *gx, *gy;
    double bw, from, to;
    int st;
    Py_buffer vx = {}, vw = {}, vgx = {}, vgy = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOdddOO", &x, &w, &bw, &from, &to, &gx, &gy)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) goto fail;
    if (w != Py_None && DBUF(w, &vw, 0, NITEMS(vx), "weights") < 0) goto fail;
    if (DBUF(gx, &vgx, 1, -1, "Gitter") < 0) goto fail;
    if (DBUF(gy, &vgy, 1, NITEMS(vgx), "Dichte") < 0) goto fail;
    ctx_init(&cx);
    st = sl_kde(&cx, (int64_t) NITEMS(vx), (const double *) vx.buf, w != Py_None ? (int64_t) NITEMS(vw) : 0,
                w != Py_None ? (const double *) vw.buf : NULL, bw, (int64_t) NITEMS(vgx), from, to, (double *) vgx.buf,
                (double *) vgy.buf);
    rel(&vx); rel(&vw); rel(&vgx); rel(&vgy);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    rel(&vx); rel(&vw); rel(&vgx); rel(&vgy);
    return NULL;
}

static PyObject *slc_kde_bw(PyObject *self, PyObject *args)
{
    PyObject *x;
    int st;
    double bw = 0.0;
    Py_buffer vx = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &x)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    ctx_init(&cx);
    st = sl_kde_bw(&cx, (int64_t) NITEMS(vx), (const double *) vx.buf, &bw);
    rel(&vx);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(bw);
}

}  /* extern "C" */

#undef DBUF
#undef NITEMS

#define PY_SSIZE_T_CLEAN

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

/* ── Puffer: bis zu 40 je Aufruf, gemeinsam freigegeben ── */

typedef struct { Py_buffer b[40]; int nb; } bufs;

static void bufs_free(bufs *B)
{
    int i;
    for (i = 0; i < B->nb; i++) PyBuffer_Release(&B->b[i]);
    B->nb = 0;
}

/* kind 'd' float64, 'i' int32; n >= 0: verlangte Laenge; Ergebnis Zeiger oder NULL (Ausnahme) */
static void *buf(bufs *B, PyObject *o, int writable, char kind, Py_ssize_t n, Py_ssize_t *len, const char *what)
{
    Py_buffer *v = &B->b[B->nb];
    int flags = PyBUF_C_CONTIGUOUS | PyBUF_FORMAT | (writable ? PyBUF_WRITABLE : 0);
    char f;
    if (PyObject_GetBuffer(o, v, flags) < 0) return NULL;
    B->nb++;
    f = v->format ? v->format[strlen(v->format) - 1] : 0;
    if ((kind == 'd' && (v->itemsize != 8 || f != 'd')) || (kind == 'i' && (v->itemsize != 4 || (f != 'i' && f != 'l')))) {
        PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat den falschen Typ", what);
        return NULL;
    }
    if (n >= 0 && v->len / v->itemsize != n) {
        PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat die falsche Laenge", what);
        return NULL;
    }
    if (len) *len = v->len / v->itemsize;
    return v->buf;
}

#define D(o, n, w) ((const double *) buf(&B, (o), 0, 'd', (n), NULL, (w)))
#define DW(o, n, w) ((double *) buf(&B, (o), 1, 'd', (n), NULL, (w)))
#define I(o, n, w) ((const int32_t *) buf(&B, (o), 0, 'i', (n), NULL, (w)))
#define IW(o, n, w) ((int32_t *) buf(&B, (o), 1, 'i', (n), NULL, (w)))
#define FAIL_IF(c) do { if (c) { bufs_free(&B); return NULL; } } while (0)

/* ── GARCH ── */

/* (eps, out, omega, alpha, beta, gamma, s2_init) */
static PyObject *slc_garch11_filter(PyObject *self, PyObject *args)
{
    PyObject *e, *o;
    double om, al, be, ga, s0;
    Py_ssize_t n;
    bufs B = {};
    const double *ep;
    double *out;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOddddd", &e, &o, &om, &al, &be, &ga, &s0)) return NULL;
    ep = (const double *) buf(&B, e, 0, 'd', -1, &n, "eps"); FAIL_IF(!ep);
    out = DW(o, n, "Ausgabe"); FAIL_IF(!out);
    ctx_init(&cx);
    st = sl_garch11_filter(&cx, (int64_t) n, ep, om, al, be, ga, s0, out);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* (e, par5, gjr, s2_init) -> nll */
static PyObject *slc_garch11_nll(PyObject *self, PyObject *args)
{
    PyObject *e, *p;
    int gjr, st;
    double s0, v = 0.0;
    Py_ssize_t n, np;
    bufs B = {};
    const double *ep, *pp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpd", &e, &p, &gjr, &s0)) return NULL;
    ep = (const double *) buf(&B, e, 0, 'd', -1, &n, "e"); FAIL_IF(!ep);
    pp = (const double *) buf(&B, p, 0, 'd', 5, &np, "par"); FAIL_IF(!pp);
    ctx_init(&cx);
    st = sl_garch11_nll(&cx, (int64_t) n, ep, gjr, (int64_t) np, pp, s0, &v);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

/* (e, theta5, gjr, s2_init, out5) -> nll; out = analytischer Gradient; sGARCH mit theta4, out4 */
static PyObject *slc_garch11_grad(PyObject *self, PyObject *args)
{
    PyObject *e, *th, *o;
    int gjr, st;
    double s0, v = 0.0;
    Py_ssize_t n, nt, no;
    bufs B = {};
    const double *ep, *tp;
    double *op;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpdO", &e, &th, &gjr, &s0, &o)) return NULL;
    ep = (const double *) buf(&B, e, 0, 'd', -1, &n, "e"); FAIL_IF(!ep);
    tp = (const double *) buf(&B, th, 0, 'd', sl_garch11_npar(gjr), &nt, "theta"); FAIL_IF(!tp);
    op = (double *) buf(&B, o, 1, 'd', sl_garch11_npar(gjr), &no, "gradient"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_garch11_grad(&cx, (int64_t) n, ep, gjr, (int64_t) nt, tp, s0, &v, (int64_t) no, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

/* (e, gjr, par_out5) -> (loglik, code) */
static PyObject *slc_garch11_fit(PyObject *self, PyObject *args)
{
    PyObject *e, *p;
    int gjr, st, code = 0;
    double ll = 0.0;
    Py_ssize_t n, np;
    bufs B = {};
    const double *ep;
    double *pp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OpO", &e, &gjr, &p)) return NULL;
    ep = (const double *) buf(&B, e, 0, 'd', -1, &n, "e"); FAIL_IF(!ep);
    pp = (double *) buf(&B, p, 1, 'd', 5, &np, "par"); FAIL_IF(!pp);
    ctx_init(&cx);
    st = sl_garch11_fit(&cx, (int64_t) n, ep, gjr, 0, NULL, (int64_t) np, pp, &ll, &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(di)", ll, code);
}

/* (e, gjr, raw, par_out5, s2_out, z_out) -> (loglik, code, method, s2_init, persistence, warn, lv_ratio) */
static PyObject *slc_garch11_estimate(PyObject *self, PyObject *args)
{
    PyObject *e, *p, *s, *z;
    int gjr, raw, st, code = 0, meth = 0, wn = 0;
    double ll = 0.0, s2i = 0.0, pers = 0.0, lvr = 0.0;
    Py_ssize_t n, np;
    bufs B = {};
    const double *ep;
    double *pp, *sp, *zp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OppOOO", &e, &gjr, &raw, &p, &s, &z)) return NULL;
    ep = (const double *) buf(&B, e, 0, 'd', -1, &n, "e"); FAIL_IF(!ep);
    pp = (double *) buf(&B, p, 1, 'd', 5, &np, "par"); FAIL_IF(!pp);
    sp = DW(s, n, "s2"); FAIL_IF(!sp);
    zp = DW(z, n, "z"); FAIL_IF(!zp);
    ctx_init(&cx);
    st = sl_garch11_estimate(&cx, (int64_t) n, ep, gjr, raw, (int64_t) np, pp, &ll, &code, &meth, sp, zp, &s2i, &pers, &wn,
                             &lvr);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(diiddid)", ll, code, meth, s2i, pers, wn, lvr);
}

/* ── GPD ── */

static PyObject *slc_gpd_nll(PyObject *self, PyObject *args)
{
    PyObject *x;
    double sc, sh, v = 0.0;
    Py_ssize_t n;
    bufs B = {};
    const double *xp;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "Odd", &x, &sc, &sh)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    ctx_init(&cx);
    st = sl_gpd_nll(&cx, (int64_t) n, xp, sc, sh, &v);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

static PyObject *slc_gpd_pwm(PyObject *self, PyObject *args)
{
    PyObject *x;
    double sc = 0.0, sh = 0.0;
    Py_ssize_t n;
    bufs B = {};
    const double *xp;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &x)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    ctx_init(&cx);
    st = sl_gpd_pwm(&cx, (int64_t) n, xp, &sc, &sh);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dd)", sc, sh);
}

static PyObject *slc_gpd_fit(PyObject *self, PyObject *args)
{
    PyObject *x;
    double sc = 0.0, sh = 0.0, ll = 0.0;
    Py_ssize_t n;
    bufs B = {};
    const double *xp;
    sl_ctx cx;
    int st, code = 0;
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &x)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    ctx_init(&cx);
    st = sl_gpd_fit(&cx, (int64_t) n, xp, 0, NULL, &sc, &sh, &ll, &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dddi)", sc, sh, ll, code);
}

/* ── DCC ── */

/* ── Backcast ── */

/* Daten der Zielfunktion: x (None: Regression), c1, c2 (None erlaubt), sp, dr, pos (int32, 1-basiert), logp */
typedef struct { int64_t m, nobs; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; } bc_in;

/* Problem (x, c1, c2, lev, sp, dr, pos, logp, objective, loss, horizon, hw) am Anfang der Argumente */
#define BC_PA(a) (a).m, (a).x, (a).c1, (a).c2, lev, (a).sp, (a).dr, (a).nobs, (a).pos, (a).logp, obj, loss, hor, hw, 0
#define BC_PARSE(fmt, ...) PyArg_ParseTuple(args, "OOOdOOOOiiid" fmt, &x, &c1, &c2, &lev, &sp, &dr, &pos, &logp, &obj, \
    &loss, &hor, &hw, __VA_ARGS__)

/* ── MS-GARCH, HMM ── */

/* (y, K, omega, alpha, beta, gamma, P, xi0, h1, h, pred, filt, lB) -> loglik */
static PyObject *slc_ms_garch_filter(PyObject *self, PyObject *args)
{
    PyObject *y, *om, *al, *be, *ga, *P, *xi, *h, *pr, *fl, *lb;
    int K, st;
    double h1, ll = 0.0;
    Py_ssize_t n, l2, l3, l4, l5, l6, m1, m2, m3, m4;
    bufs B = {};
    const double *yp, *a1, *a2, *a3, *a4, *a5, *a6;
    double *o1, *o2, *o3, *o4;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOOOOdOOOO", &y, &K, &om, &al, &be, &ga, &P, &xi, &h1, &h, &pr, &fl, &lb)) return NULL;
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    a1 = D(om, K, "omega"); FAIL_IF(!a1);
    a2 = (const double *) buf(&B, al, 0, 'd', K, &l2, "alpha"); FAIL_IF(!a2);
    a3 = (const double *) buf(&B, be, 0, 'd', K, &l3, "beta"); FAIL_IF(!a3);
    a4 = (const double *) buf(&B, ga, 0, 'd', K, &l4, "gamma"); FAIL_IF(!a4);
    a5 = (const double *) buf(&B, P, 0, 'd', (Py_ssize_t) K * K, &l5, "P"); FAIL_IF(!a5);
    a6 = (const double *) buf(&B, xi, 0, 'd', K, &l6, "xi0"); FAIL_IF(!a6);
    o1 = (double *) buf(&B, h, 1, 'd', n * K, &m1, "h"); FAIL_IF(!o1);
    o2 = (double *) buf(&B, pr, 1, 'd', n * K, &m2, "pred"); FAIL_IF(!o2);
    o3 = (double *) buf(&B, fl, 1, 'd', n * K, &m3, "filt"); FAIL_IF(!o3);
    o4 = (double *) buf(&B, lb, 1, 'd', n * K, &m4, "lB"); FAIL_IF(!o4);
    ctx_init(&cx);
    st = sl_msgarch_filter(&cx, (int64_t) n, yp, K, a1, (int64_t) l2, a2, (int64_t) l3, a3, (int64_t) l4, a4, (int64_t) l5,
                           a5, (int64_t) l6, a6, h1, (int64_t) m1, o1, (int64_t) m2, o2, (int64_t) m3, o3,
                           (int64_t) m4, o4, &ll);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ll);
}

static PyObject *slc_ms_garch_npar(PyObject *self, PyObject *args)
{
    int K, gjr;
    (void) self;
    if (!PyArg_ParseTuple(args, "ip", &K, &gjr)) return NULL;
    return PyLong_FromLong(sl_msgarch_npar(K, gjr));
}

static PyObject *slc_ms_garch_maxstart(PyObject *self, PyObject *args)
{
    (void) self; (void) args;
    return PyLong_FromLong(SL_MSGARCH_MAXSTART);
}

/* (y, theta, K, gjr, h1) -> nll */
static PyObject *slc_ms_garch_nll(PyObject *self, PyObject *args)
{
    PyObject *y, *th;
    int K, gjr, st;
    double h1, v = 0.0;
    Py_ssize_t n, nt;
    bufs B = {};
    const double *yp, *tp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOipd", &y, &th, &K, &gjr, &h1)) return NULL;
    if (K < 1 || K > 1000) { PyErr_SetString(PyExc_ValueError, "interner Fehler: K"); return NULL; }
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    tp = (const double *) buf(&B, th, 0, 'd', sl_msgarch_npar(K, gjr), &nt, "theta"); FAIL_IF(!tp);
    ctx_init(&cx);
    st = sl_msgarch_nll(&cx, (int64_t) n, yp, K, gjr, (int64_t) nt, tp, h1, &v);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

/* (y, theta, K, gjr, h1, out[npar]) -> nll; out = analytischer Gradient */
static PyObject *slc_ms_garch_grad(PyObject *self, PyObject *args)
{
    PyObject *y, *th, *o;
    int K, gjr, st;
    double h1, v = 0.0;
    Py_ssize_t n, nt, no;
    bufs B = {};
    const double *yp, *tp;
    double *op;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOipdO", &y, &th, &K, &gjr, &h1, &o)) return NULL;
    if (K < 1 || K > 64) { PyErr_SetString(PyExc_ValueError, "interner Fehler: K"); return NULL; }
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    tp = (const double *) buf(&B, th, 0, 'd', sl_msgarch_npar(K, gjr), &nt, "theta"); FAIL_IF(!tp);
    op = (double *) buf(&B, o, 1, 'd', sl_msgarch_npar(K, gjr), &no, "gradient"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_msgarch_grad(&cx, (int64_t) n, yp, K, gjr, (int64_t) nt, tp, h1, &v, (int64_t) no, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

/* (y, K, gjr, h1, all, out[npar * SL_MSGARCH_MAXSTART]) -> nstart */
static PyObject *slc_ms_garch_starts(PyObject *self, PyObject *args)
{
    PyObject *y, *o;
    int K, gjr, st, ns = 0, all;
    double h1;
    Py_ssize_t n, no;
    bufs B = {};
    const double *yp;
    double *op;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OipdpO", &y, &K, &gjr, &h1, &all, &o)) return NULL;
    if (K < 2 || K > 64) { PyErr_Format(PyExc_ValueError, "MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: %d)", K); return NULL; }
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    op = (double *) buf(&B, o, 1, 'd', SL_MSGARCH_MAXSTART * (Py_ssize_t) sl_msgarch_npar(K, gjr), &no, "starts");
    FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_msgarch_starts(&cx, (int64_t) n, yp, K, gjr, h1, all, &ns, (int64_t) no, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(ns);
}

/* (y, K, gjr, starts (npar x ns, spaltenweise), ns, h1, theta_out) -> (value, code) */
static PyObject *slc_ms_garch_fitstarts(PyObject *self, PyObject *args)
{
    PyObject *y, *s, *o;
    int K, gjr, ns, st, code = 0, np;
    double h1, v = 0.0;
    Py_ssize_t n, nsp, no;
    bufs B = {};
    const double *yp, *sp;
    double *op;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OipOidO", &y, &K, &gjr, &s, &ns, &h1, &o)) return NULL;
    if (K < 1 || K > 1000 || ns < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: K"); return NULL; }
    np = sl_msgarch_npar(K, gjr);
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    sp = (const double *) buf(&B, s, 0, 'd', (Py_ssize_t) np * ns, &nsp, "starts"); FAIL_IF(!sp);
    op = (double *) buf(&B, o, 1, 'd', np, &no, "theta"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_msgarch_fit(&cx, (int64_t) n, yp, K, gjr, ns, (int64_t) nsp, sp, h1, 0, NULL, (int64_t) no, op, &v, &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(di)", v, code);
}

/* (y, K, gjr, omega, alpha, beta, gamma, P, regimes, s2) -> (loglik, code) */
static PyObject *slc_ms_garch_estimate(PyObject *self, PyObject *args)
{
    PyObject *y, *om, *al, *be, *ga, *P, *rg, *s2;
    int K, gjr, st, code = 0, nt = 1;
    double ll = 0.0;
    Py_ssize_t n, n5;
    bufs B = {};
    const double *yp;
    double *o1, *o2, *o3, *o4, *o5, *o7;
    int32_t *o6;
    sl_ctx cx;
    (void) self;
    /* letztes Argument (optional) Zahl der Threads */
    if (!PyArg_ParseTuple(args, "OipOOOOOOO|i", &y, &K, &gjr, &om, &al, &be, &ga, &P, &rg, &s2, &nt)) return NULL;
    if (K < 2 || K > 64) { PyErr_Format(PyExc_ValueError, "MS-GARCH: Anzahl Regime muss zwischen 2 und 64 liegen (erhalten: %d)", K); return NULL; }
    yp = (const double *) buf(&B, y, 0, 'd', -1, &n, "y"); FAIL_IF(!yp);
    o1 = DW(om, K, "omega"); FAIL_IF(!o1);
    o2 = DW(al, K, "alpha"); FAIL_IF(!o2);
    o3 = DW(be, K, "beta"); FAIL_IF(!o3);
    o4 = DW(ga, K, "gamma"); FAIL_IF(!o4);
    o5 = (double *) buf(&B, P, 1, 'd', (Py_ssize_t) K * K, &n5, "P"); FAIL_IF(!o5);
    o6 = IW(rg, n, "regimes"); FAIL_IF(!o6);
    o7 = DW(s2, n, "s2"); FAIL_IF(!o7);
    ctx_init(&cx);
    st = sl_msgarch_estimate_mt(&cx, (int64_t) n, yp, K, gjr, o1, o2, o3, o4, (int64_t) n5, o5, o6, o7, &ll, &code, nt);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(di)", ll, code);
}

/* (x, K, win, max_iter, tol, mu, S, A) -> (ll, iter) */
static PyObject *slc_hmm_em_univ(PyObject *self, PyObject *args)
{
    PyObject *x, *mu, *S, *A;
    int K, win, mi, st, it = 0;
    double tol, ll = 0.0;
    Py_ssize_t n, n3;
    bufs B = {};
    const double *xp;
    double *o1, *o2, *o3;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiiidOOO", &x, &K, &win, &mi, &tol, &mu, &S, &A)) return NULL;
    if (K < 2 || K > 64) { PyErr_Format(PyExc_ValueError, "HMM: Anzahl Zustaende muss zwischen 2 und 64 liegen (erhalten: %d)", K); return NULL; }
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    o1 = DW(mu, K, "mu"); FAIL_IF(!o1);
    o2 = DW(S, K, "S"); FAIL_IF(!o2);
    o3 = (double *) buf(&B, A, 1, 'd', (Py_ssize_t) K * K, &n3, "A"); FAIL_IF(!o3);
    ctx_init(&cx);
    st = sl_hmm_em_univ(&cx, (int64_t) n, xp, K, win, mi, tol, o1, o2, (int64_t) n3, o3, &ll, &it);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(di)", ll, it);
}

/* (lB, n, K, lA, lp0, path_out) */
static PyObject *slc_hmm_viterbi(PyObject *self, PyObject *args)
{
    PyObject *lB, *lA, *lp, *o;
    Py_ssize_t n, na, nb;
    int K, st;
    bufs B = {};
    const double *a, *b, *c;
    int32_t *op;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniOOO", &lB, &n, &K, &lA, &lp, &o)) return NULL;
    a = (const double *) buf(&B, lB, 0, 'd', (Py_ssize_t) n * K, &na, "lB"); FAIL_IF(!a);
    b = (const double *) buf(&B, lA, 0, 'd', (Py_ssize_t) K * K, &nb, "lA"); FAIL_IF(!b);
    c = D(lp, K, "lp0"); FAIL_IF(!c);
    op = IW(o, n, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_hmm_viterbi(&cx, (int64_t) n, K, (int64_t) na, a, (int64_t) nb, b, c, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* ── Bootstrap-Kerne: erstes Argument der Zustand (32 Byte), Ausgaben vom Aufrufer ── */

#define BOOT_DONE(st)                                                    \
    do {                                                                 \
        if ((st) == SL_OK) memcpy(sdst, r.s, 32);                        \
        bufs_free(&B);                                                   \
        if (finish(&cx, (st)) < 0) return NULL;                          \
        Py_RETURN_NONE;                                                  \
    } while (0)

}  /* extern "C" */

#undef D
#undef DW
#undef I
#undef IW
#undef FAIL_IF
#undef BC_PA
#undef BC_PARSE
#undef BOOT_DONE

#define PY_SSIZE_T_CLEAN

#include <math.h>

#include <vector>

#include "core/slc_gnu_rbase2.h"

extern "C" {

static inline int get_buf2(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                           Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

/* p.adjust: (p, n, method, out) */
static PyObject *slc_r_p_adjust(PyObject *self, PyObject *args)
{
    PyObject *p, *o;
    double n;
    int method, st;
    Py_buffer vp = {}, vo = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "OdiO", &p, &n, &method, &o)) return NULL;
    if (DBUF(p, &vp, 0, -1, "p") < 0) return NULL;
    if (DBUF(o, &vo, 1, NITEMS(vp), "Ausgabe") < 0) { rel(&vp); return NULL; }
    st = sl_r_p_adjust(NITEMS(vp), (const double *) vp.buf, n, method, (double *) vo.buf);
    rel(&vp); rel(&vo);
    if (st) return PyErr_NoMemory();
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gmo_methods[] = {
    {"slc_kde", slc_kde, METH_VARARGS, "slc_kde(x, w, bw, from, to, xgrid, y)"},
    {"slc_kde_bw", slc_kde_bw, METH_VARARGS, "slc_kde_bw(x) -> Bandbreite"},
    {"slc_garch11_filter", slc_garch11_filter, METH_VARARGS, "GARCH-Filter"},
    {"slc_garch11_nll", slc_garch11_nll, METH_VARARGS, "GARCH-NLL"},
    {"slc_garch11_fit", slc_garch11_fit, METH_VARARGS, "GARCH-ML"},
    {"slc_garch11_grad", slc_garch11_grad, METH_VARARGS, "GARCH-NLL mit analytischem Gradienten"},
    {"slc_garch11_estimate", slc_garch11_estimate, METH_VARARGS, "GARCH-Stufe wie .fit_garch11"},
    {"slc_gpd_nll", slc_gpd_nll, METH_VARARGS, "GPD-NLL"},
    {"slc_gpd_pwm", slc_gpd_pwm, METH_VARARGS, "GPD-PWM"},
    {"slc_gpd_fit", slc_gpd_fit, METH_VARARGS, "GPD-ML"},
    {"slc_ms_garch_filter", slc_ms_garch_filter, METH_VARARGS, "MS-GARCH-Filter"},
    {"slc_ms_garch_npar", slc_ms_garch_npar, METH_VARARGS, "Zahl der MS-GARCH-Parameter"},
    {"slc_ms_garch_maxstart", slc_ms_garch_maxstart, METH_NOARGS, "höchste Zahl der MS-GARCH-Startpunkte"},
    {"slc_ms_garch_nll", slc_ms_garch_nll, METH_VARARGS, "MS-GARCH-NLL"},
    {"slc_ms_garch_grad", slc_ms_garch_grad, METH_VARARGS, "MS-GARCH-NLL mit analytischem Gradienten"},
    {"slc_ms_garch_starts", slc_ms_garch_starts, METH_VARARGS, "MS-GARCH-Startpunkte"},
    {"slc_ms_garch_fitstarts", slc_ms_garch_fitstarts, METH_VARARGS, "MS-GARCH-BFGS ab Startpunkten"},
    {"slc_ms_garch_estimate", slc_ms_garch_estimate, METH_VARARGS, "MS-GARCH wie .ms_garch_fit"},
    {"slc_hmm_em_univ", slc_hmm_em_univ, METH_VARARGS, "univariates HMM-EM"},
    {"slc_hmm_viterbi", slc_hmm_viterbi, METH_VARARGS, "Viterbi"},
    {"slc_r_p_adjust", slc_r_p_adjust, METH_VARARGS, "slc_r_p_adjust(p, n, method, out) (p.adjust wie R)"},
    {"gmo_kde_range", py_gmo_kde_range, METH_VARARGS, "gmo_kde_range(x, cut, bw, out): op 63 Art 13"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

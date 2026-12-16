/* python/src/_ext_gla.cpp -- Hüllen des Bereichs GLA im Modul simlev._ext (Methodentabelle simlev_ext_gla_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_gla_research.h nur fuer die Rechenart des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_gla_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_gla_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _gla_lib_linalg.py)
// ---------------------------------------------------------------------------

namespace {

// gla_lsfit_resid(x, out): Residuen a - b (op 63 Art 12): x = (a, b) -> out nx / 2
PyObject* py_gla_lsfit_resid(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:gla_lsfit_resid", &ox, &oout)) return nullptr;
    const double par[1] = {12};
    return ext::rv_call("gla_lsfit_resid", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_12(nx, x, 1, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gkx_ctx.h"
#include "core/slc_gla_linalg.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "d", (len), (what))
#define NITEMS(v) ((v).len / (v).itemsize)

static int check_dim(Py_ssize_t a, const char *what)
{
    if (a < 0) { PyErr_Format(PyExc_ValueError, "interner Fehler: %s negativ", what); return -1; }
    return 0;
}

/* a b ohne Überlauf (a, b >= 0); -1 mit Meldung, wenn nicht darstellbar */
static Py_ssize_t prod_dim(Py_ssize_t a, Py_ssize_t b, const char *what)
{
    Py_ssize_t p;
    if (__builtin_mul_overflow(a, b, &p)) {
        PyErr_Format(PyExc_ValueError, "interner Fehler: Länge von %s nicht darstellbar", what);
        return -1;
    }
    return p;
}

/* erwartete Länge für DBUF: bei Überlauf Abbruch über return NULL */
#define PROD(a, b, what, ziel) do { if (((ziel) = prod_dim((a), (b), (what))) < 0) return NULL; } while (0)

/* ── lineare Algebra ── */

static PyObject *slc_chol(PyObject *self, PyObject *args)
{
    PyObject *a, *o;
    Py_ssize_t n, nn;
    int st;
    Py_buffer va = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOn", &a, &o, &n) || check_dim(n, "n") < 0) return NULL;
    PROD(n, n, "a", nn);
    if (DBUF(a, &va, 0, nn, "a") < 0) return NULL;
    if (DBUF(o, &vo, 1, nn, "Ausgabe") < 0) { rel(&va); return NULL; }
    ctx_init(&cx);
    st = sl_chol(&cx, n, (int64_t) NITEMS(va), (const double *) va.buf, (int64_t) NITEMS(vo), (double *) vo.buf);
    rel(&va); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_chol_band(PyObject *self, PyObject *args)
{
    PyObject *ab;
    Py_ssize_t n, nab;
    int kd, st;
    Py_buffer v = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "Oni", &ab, &n, &kd) || check_dim(n, "n") < 0 || check_dim(kd, "kd") < 0) return NULL;
    PROD(n, (Py_ssize_t) kd + 1, "ab", nab);
    if (DBUF(ab, &v, 1, nab, "ab") < 0) return NULL;
    ctx_init(&cx);
    st = sl_chol_band(&cx, n, kd, (int64_t) NITEMS(v), (double *) v.buf);
    rel(&v);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_trisolve(PyObject *self, PyObject *args)
{
    PyObject *r, *b;
    Py_ssize_t n, nrhs, nr, nb;
    int upper, trans, st;
    Py_buffer vr = {}, vb = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnnpp", &r, &b, &n, &nrhs, &upper, &trans) || check_dim(n, "n") < 0 ||
        check_dim(nrhs, "nrhs") < 0)
        return NULL;
    PROD(n, n, "r", nr);
    PROD(n, nrhs, "b", nb);
    if (DBUF(r, &vr, 0, nr, "r") < 0) return NULL;
    if (DBUF(b, &vb, 1, nb, "b") < 0) { rel(&vr); return NULL; }
    ctx_init(&cx);
    st = sl_trisolve(&cx, n, nrhs, (int64_t) NITEMS(vr), (const double *) vr.buf, upper, trans, (int64_t) NITEMS(vb),
                     (double *) vb.buf);
    rel(&vr); rel(&vb);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_solve_spd(PyObject *self, PyObject *args)
{
    PyObject *a, *b;
    Py_ssize_t n, nrhs, na, nb;
    int st;
    Py_buffer va = {}, vb = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnn", &a, &b, &n, &nrhs) || check_dim(n, "n") < 0 || check_dim(nrhs, "nrhs") < 0)
        return NULL;
    PROD(n, n, "a", na);
    PROD(n, nrhs, "b", nb);
    if (DBUF(a, &va, 0, na, "a") < 0) return NULL;
    if (DBUF(b, &vb, 1, nb, "b") < 0) { rel(&va); return NULL; }
    ctx_init(&cx);
    st = sl_solve_spd(&cx, n, nrhs, (int64_t) NITEMS(va), (const double *) va.buf, (int64_t) NITEMS(vb),
                      (double *) vb.buf, NULL);
    rel(&va); rel(&vb);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_logdet_spd(PyObject *self, PyObject *args)
{
    PyObject *a;
    Py_ssize_t n, na;
    int st;
    double ld = 0.0;
    Py_buffer va = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "On", &a, &n) || check_dim(n, "n") < 0) return NULL;
    PROD(n, n, "a", na);
    if (DBUF(a, &va, 0, na, "a") < 0) return NULL;
    ctx_init(&cx);
    st = sl_logdet_spd(&cx, n, (int64_t) NITEMS(va), (const double *) va.buf, &ld);
    rel(&va);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ld);
}

static PyObject *slc_eigen_sym(PyObject *self, PyObject *args)
{
    PyObject *a, *val, *vec;
    Py_ssize_t n, na;
    int st;
    Py_buffer va = {}, vv = {}, vw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnOO", &a, &n, &val, &vec) || check_dim(n, "n") < 0) return NULL;
    PROD(n, n, "a", na);
    if (DBUF(a, &va, 0, na, "a") < 0) return NULL;
    if (DBUF(val, &vv, 1, n, "values") < 0) { rel(&va); return NULL; }
    if (vec != Py_None && DBUF(vec, &vw, 1, na, "vectors") < 0) { rel(&va); rel(&vv); return NULL; }
    ctx_init(&cx);
    st = sl_eigen_sym(&cx, n, (int64_t) NITEMS(va), (const double *) va.buf, vec != Py_None, (double *) vv.buf,
                      vec != Py_None ? (int64_t) NITEMS(vw) : 0, vec != Py_None ? (double *) vw.buf : NULL);
    rel(&va); rel(&vv); rel(&vw);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* ── Matrixprodukt ── */

typedef int (*mm_fn)(sl_ctx *, int64_t, int64_t, int64_t, int64_t, const double *, int64_t, const double *, int64_t,
                     double *);

static PyObject *mm(PyObject *args, mm_fn f, int kind)
{
    PyObject *a, *b, *c;
    Py_ssize_t m, k, n, la, lb, lc;
    int st;
    Py_buffer va = {}, vb = {}, vc = {};
    sl_ctx cx;
    if (!PyArg_ParseTuple(args, "OOOnnn", &a, &b, &c, &m, &k, &n)) return NULL;
    if (check_dim(m, "m") < 0 || check_dim(k, "k") < 0 || check_dim(n, "n") < 0) return NULL;
    PROD(m, k, "x", la);
    if (kind == 0) { PROD(k, n, "y", lb); PROD(m, n, "Ausgabe", lc); }       /* A B */
    else if (kind == 1) { PROD(m, n, "y", lb); PROD(k, n, "Ausgabe", lc); }  /* X'Y */
    else { PROD(n, k, "y", lb); PROD(m, n, "Ausgabe", lc); }                 /* X Y' */
    if (DBUF(a, &va, 0, la, "x") < 0) return NULL;
    if (DBUF(b, &vb, 0, lb, "y") < 0) { rel(&va); return NULL; }
    if (DBUF(c, &vc, 1, lc, "Ausgabe") < 0) { rel(&va); rel(&vb); return NULL; }
    ctx_init(&cx);
    st = f(&cx, m, k, n, (int64_t) NITEMS(va), (const double *) va.buf, (int64_t) NITEMS(vb),
           (const double *) vb.buf, (int64_t) NITEMS(vc), (double *) vc.buf);
    rel(&va); rel(&vb); rel(&vc);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* C-Namen py_*: slc_matmul usw. sind die inneren Kernfunktionen (Python-Namen bleiben slc_*) */
static PyObject *py_matmul(PyObject *s, PyObject *a) { (void) s; return mm(a, sl_matmul, 0); }
static PyObject *py_crossprod(PyObject *s, PyObject *a) { (void) s; return mm(a, sl_crossprod, 1); }
static PyObject *py_tcrossprod(PyObject *s, PyObject *a) { (void) s; return mm(a, sl_tcrossprod, 2); }

/* ── kleinste Quadrate, Logit-IRLS ── */

static PyObject *slc_lsfit(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *w, *coef, *fit, *perm;
    Py_ssize_t m, nx;
    int n, pivot, st, rank = 0;
    double tol;
    Py_buffer vx = {}, vy = {}, vw = {}, vc = {}, vf = {}, vp = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOnidiOOO", &x, &y, &w, &m, &n, &tol, &pivot, &coef, &fit, &perm)) return NULL;
    if (check_dim(m, "m") < 0 || check_dim(n, "n") < 0) return NULL;
    PROD(m, n, "x", nx);
    if (DBUF(x, &vx, 0, nx, "x") < 0) goto fail;
    if (DBUF(y, &vy, 0, m, "y") < 0) goto fail;
    if (w != Py_None && DBUF(w, &vw, 0, m, "w") < 0) goto fail;
    if (DBUF(coef, &vc, 1, n, "coef") < 0) goto fail;
    if (DBUF(fit, &vf, 1, m, "fitted") < 0) goto fail;
    if (get_buf(perm, &vp, 1, 4, "iIl", n, "pivot (int32)") < 0) goto fail;
    ctx_init(&cx);
    st = sl_lsfit(&cx, m, n, (int64_t) NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy),
                  (const double *) vy.buf, w != Py_None ? (int64_t) NITEMS(vw) : 0,
                  w != Py_None ? (const double *) vw.buf : NULL, tol, pivot, (double *) vc.buf,
                  (double *) vf.buf, &rank, (int32_t *) vp.buf);
    rel(&vx); rel(&vy); rel(&vw); rel(&vc); rel(&vf); rel(&vp);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(rank);
fail:
    rel(&vx); rel(&vy); rel(&vw); rel(&vc); rel(&vf); rel(&vp);
    return NULL;
}

static PyObject *slc_logit_irls(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *coef;
    Py_ssize_t m, nx;
    int n, maxit, st, conv = 0;
    double tol;
    Py_buffer vx = {}, vy = {}, vc = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOniidO", &x, &y, &m, &n, &maxit, &tol, &coef)) return NULL;
    if (check_dim(m, "m") < 0 || check_dim(n, "n") < 0) return NULL;
    PROD(m, n, "x", nx);
    if (DBUF(x, &vx, 0, nx, "x") < 0) goto fail;
    if (DBUF(y, &vy, 0, m, "y") < 0) goto fail;
    if (DBUF(coef, &vc, 1, n, "coef") < 0) goto fail;
    ctx_init(&cx);
    st = sl_logit_irls(&cx, m, n, (int64_t) NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy),
                       (const double *) vy.buf, maxit, tol, (double *) vc.buf, &conv);
    rel(&vx); rel(&vy); rel(&vc);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(conv);
fail:
    rel(&vx); rel(&vy); rel(&vc);
    return NULL;
}

/* ── Stineman ── */

static PyObject *slc_stineman(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *xo, *o;
    int st;
    Py_buffer vx = {}, vy = {}, vxo = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOO", &x, &y, &xo, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) goto fail;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) goto fail;
    if (DBUF(xo, &vxo, 0, -1, "xout") < 0) goto fail;
    if (DBUF(o, &vo, 1, NITEMS(vxo), "Ausgabe") < 0) goto fail;
    ctx_init(&cx);
    st = sl_stineman(&cx, (int64_t) NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy), (const double *) vy.buf,
                     (int64_t) NITEMS(vxo), (const double *) vxo.buf, (double *) vo.buf);
    rel(&vx); rel(&vy); rel(&vxo); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    rel(&vx); rel(&vy); rel(&vxo); rel(&vo);
    return NULL;
}

static PyObject *slc_stineman_slopes(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *o;
    int scale, st;
    Py_buffer vx = {}, vy = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpO", &x, &y, &scale, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) goto fail;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) goto fail;
    if (DBUF(o, &vo, 1, NITEMS(vx), "Ausgabe") < 0) goto fail;
    ctx_init(&cx);
    st = sl_stineman_slopes(&cx, (int64_t) NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy),
                            (const double *) vy.buf, scale, (double *) vo.buf);
    rel(&vx); rel(&vy); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    rel(&vx); rel(&vy); rel(&vo);
    return NULL;
}

static PyObject *slc_stineman_eval(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *yp, *xo, *o;
    int st;
    Py_buffer vx = {}, vy = {}, vp = {}, vxo = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOO", &x, &y, &yp, &xo, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) goto fail;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) goto fail;
    if (DBUF(yp, &vp, 0, NITEMS(vx), "yp") < 0) goto fail;
    if (DBUF(xo, &vxo, 0, -1, "xout") < 0) goto fail;
    if (DBUF(o, &vo, 1, NITEMS(vxo), "Ausgabe") < 0) goto fail;
    ctx_init(&cx);
    st = sl_stineman_eval(&cx, (int64_t) NITEMS(vx), (const double *) vx.buf, (int64_t) NITEMS(vy),
                          (const double *) vy.buf, (int64_t) NITEMS(vp), (const double *) vp.buf, (int64_t) NITEMS(vxo),
                          (const double *) vxo.buf, (double *) vo.buf);
    rel(&vx); rel(&vy); rel(&vp); rel(&vxo); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    rel(&vx); rel(&vy); rel(&vp); rel(&vxo); rel(&vo);
    return NULL;
}

/* ── Glaettungsspline ── */

static PyObject *slc_smspline_fit(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *w, *kn, *g, *gam;
    int st;
    int64_t nk = 0, n;
    double lam, lo = 0.0, df = 0.0, gcv = 0.0;
    Py_buffer vx = {}, vy = {}, vw = {}, vk = {}, vg = {}, va = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOdOOO", &x, &y, &w, &lam, &kn, &g, &gam)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) goto fail;
    n = (int64_t) NITEMS(vx);
    if (DBUF(y, &vy, 0, n, "y") < 0) goto fail;
    if (w != Py_None && DBUF(w, &vw, 0, n, "w") < 0) goto fail;
    if (DBUF(kn, &vk, 1, n, "knots") < 0) goto fail;
    if (DBUF(g, &vg, 1, n, "g") < 0) goto fail;
    if (DBUF(gam, &va, 1, n, "gam") < 0) goto fail;
    ctx_init(&cx);
    st = sl_smspline_fit(&cx, n, (const double *) vx.buf, (int64_t) NITEMS(vy), (const double *) vy.buf,
                         w != Py_None ? (int64_t) NITEMS(vw) : 0, w != Py_None ? (const double *) vw.buf : NULL, lam,
                         &nk, (double *) vk.buf, (double *) vg.buf, (double *) va.buf, &lo, &df, &gcv);
    rel(&vx); rel(&vy); rel(&vw); rel(&vk); rel(&vg); rel(&va);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("Lddd", (long long) nk, lo, df, gcv);
fail:
    rel(&vx); rel(&vy); rel(&vw); rel(&vk); rel(&vg); rel(&va);
    return NULL;
}

static PyObject *slc_smspline_predict(PyObject *self, PyObject *args)
{
    PyObject *kn, *g, *gam, *xo, *o;
    int st;
    Py_buffer vk = {}, vg = {}, va = {}, vxo = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOO", &kn, &g, &gam, &xo, &o)) return NULL;
    if (DBUF(kn, &vk, 0, -1, "knots") < 0) goto fail;
    if (DBUF(g, &vg, 0, NITEMS(vk), "g") < 0) goto fail;
    if (DBUF(gam, &va, 0, NITEMS(vk), "gam") < 0) goto fail;
    if (DBUF(xo, &vxo, 0, -1, "x") < 0) goto fail;
    if (DBUF(o, &vo, 1, NITEMS(vxo), "Ausgabe") < 0) goto fail;
    ctx_init(&cx);
    st = sl_smspline_predict(&cx, (int64_t) NITEMS(vk), (const double *) vk.buf, (int64_t) NITEMS(vg),
                             (const double *) vg.buf, (int64_t) NITEMS(va), (const double *) va.buf,
                             (int64_t) NITEMS(vxo), (const double *) vxo.buf, (double *) vo.buf);
    rel(&vk); rel(&vg); rel(&va); rel(&vxo); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
fail:
    rel(&vk); rel(&vg); rel(&va); rel(&vxo); rel(&vo);
    return NULL;
}

/* ── Kerndichte ── */

}  /* extern "C" */

#undef DBUF
#undef NITEMS
#undef PROD

#define PY_SSIZE_T_CLEAN

#include <math.h>

#include "core/slc_gla_rbase.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#define DBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

/* approx: (x, y, v, method, yleft, yright, f, out); x, y gleich lang, out wie v */
static PyObject *py_r_approx(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *v, *o;
    int method, st;
    double yl, yr, f;
    Py_buffer vx = {}, vy = {}, vv = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOidddO", &x, &y, &v, &method, &yl, &yr, &f, &o)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (DBUF(y, &vy, 0, NITEMS(vx), "y") < 0) { rel(&vx); return NULL; }
    if (DBUF(v, &vv, 0, -1, "v") < 0) { rel(&vx); rel(&vy); return NULL; }
    if (DBUF(o, &vo, 1, NITEMS(vv), "Ausgabe") < 0) { rel(&vx); rel(&vy); rel(&vv); return NULL; }
    ctx_init(&cx);
    st = sl_r_approx(&cx, NITEMS(vx), (const double *) vx.buf, NITEMS(vy), (const double *) vy.buf, NITEMS(vv),
                     (const double *) vv.buf, method, yl, yr, f, (double *) vo.buf);
    rel(&vx); rel(&vy); rel(&vv); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* weitere long-double-Wege (slc_gnu_rbase_num.cpp), wie Julia */

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gla_methods[] = {
    {"slc_chol", slc_chol, METH_VARARGS, "slc_chol(a, out, n): R mit R'R = a (spaltenweise)"},
    {"slc_chol_band", slc_chol_band, METH_VARARGS, "slc_chol_band(ab, n, kd): Band-Cholesky an Ort und Stelle"},
    {"slc_trisolve", slc_trisolve, METH_VARARGS, "slc_trisolve(r, b, n, nrhs, upper, trans): b <- op(T)^-1 b"},
    {"slc_solve_spd", slc_solve_spd, METH_VARARGS, "slc_solve_spd(a, b, n, nrhs): b <- a^-1 b"},
    {"slc_logdet_spd", slc_logdet_spd, METH_VARARGS, "slc_logdet_spd(a, n) -> log det a"},
    {"slc_eigen_sym", slc_eigen_sym, METH_VARARGS, "slc_eigen_sym(a, n, values, vectors_or_None)"},
    {"slc_matmul", py_matmul, METH_VARARGS, "slc_matmul(a, b, c, m, k, n): c = a b"},
    {"slc_crossprod", py_crossprod, METH_VARARGS, "slc_crossprod(x, y, c, m, k, n): c = x'y"},
    {"slc_tcrossprod", py_tcrossprod, METH_VARARGS, "slc_tcrossprod(x, y, c, m, k, n): c = x y'"},
    {"slc_lsfit", slc_lsfit, METH_VARARGS, "slc_lsfit(x, y, w, m, n, tol, pivot, coef, fitted, perm) -> rank"},
    {"slc_logit_irls", slc_logit_irls, METH_VARARGS, "slc_logit_irls(x, y, m, n, maxit, tol, coef) -> converged"},
    {"slc_stineman", slc_stineman, METH_VARARGS, "slc_stineman(x, y, xout, out)"},
    {"slc_stineman_slopes", slc_stineman_slopes, METH_VARARGS, "slc_stineman_slopes(x, y, scale, out)"},
    {"slc_stineman_eval", slc_stineman_eval, METH_VARARGS, "slc_stineman_eval(x, y, yp, xout, out)"},
    {"slc_smspline_fit", slc_smspline_fit, METH_VARARGS, "slc_smspline_fit(x, y, w, lambda, knots, g, gam) -> (nk, lambda, df, gcv)"},
    {"slc_smspline_predict", slc_smspline_predict, METH_VARARGS, "slc_smspline_predict(knots, g, gam, x, out)"},
    {"slc_r_approx", py_r_approx, METH_VARARGS, "slc_r_approx(x, y, v, method, yleft, yright, f, out): approx wie R"},
    {"gla_lsfit_resid", py_gla_lsfit_resid, METH_VARARGS, "gla_lsfit_resid(x, out): op 63 Art 12"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

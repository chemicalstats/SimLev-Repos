/*
 * src/_ext_slc_bst.cpp -- Huellen der Hilfsrechnungen des Bootstraps (seit 1.6.7; core/slc_bst.h)
 *
 * _ess_design (Zuteilung), _fit_tail, die Zweige evt und tails von _prepare_method_info, _prepare_regime_info,
 * _prepare_ms_info (nach dem Fit) und die Richtung der Kennzahlen in summary() einer Studie (simlev/bootstrap.py).
 * Felder als float64 (Matrizen in Spaltenfolge), int32 bzw. uint8; Ausgaben in vom Aufrufer angelegte numpy-Felder. Die
 * Python-Seite prueft die Eingaben, setzt Namen und Meldungen aus den Codes. Gegenstuecke: r/src/bst_r.cpp,
 * julia/src/slib_bst.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_bst.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, len, what) hull_buf((o), (v), 1, 1, "B?", (len), (what), 0)

/* slc_bst_ess_alloc(ess, group int32 | None, budget, n_variants, weight_alloc, n_sims, total, weight) -> n_zero */
static PyObject *slc_bst_ess_alloc(PyObject *self, PyObject *args)
{
    PyObject *e, *g, *o[5];
    double budget;
    Py_buffer ve = {}, vg = {}, vo[5] = {};
    int64_t nz = 0;
    int st, k;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOdOOOOO", &e, &g, &budget, &o[0], &o[1], &o[2], &o[3], &o[4])) return NULL;
    if (DBUF(e, &ve, 0, -1, "ess") < 0) return NULL;
    const Py_ssize_t m = ve.len / 8;
    if (hull_buf(g, &vg, 0, 4, "il", m, "group", 1) < 0) { rel(&ve); return NULL; }
    for (k = 0; k < 5; k++)
        if (DBUF(o[k], &vo[k], 1, m, "out") < 0) { rel(&ve); rel(&vg); while (k-- > 0) rel(&vo[k]); return NULL; }
    ctx_init(&cx);
    st = sl_bst_ess_alloc(&cx, m, (const double *) ve.buf, g == Py_None ? NULL : (const int32_t *) vg.buf, budget,
                          (double *) vo[0].buf, (double *) vo[1].buf, (double *) vo[2].buf, (double *) vo[3].buf,
                          (double *) vo[4].buf, &nz);
    rel(&ve); rel(&vg);
    for (k = 0; k < 5; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) nz);
}

/* slc_bst_fit_tail(x, prob, left, regel, out3, mask) -> (method, ne, code) */
static PyObject *slc_bst_fit_tail(PyObject *self, PyObject *args)
{
    PyObject *x, *out, *mask;
    double prob;
    int left, regel, meth = 0, code = 0, st;
    int64_t ne = 0;
    Py_buffer vx = {}, vo = {}, vm = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdiiOO", &x, &prob, &left, &regel, &out, &mask)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    if (DBUF(out, &vo, 1, 3, "out") < 0) { rel(&vx); return NULL; }
    if (BBUF(mask, &vm, n, "mask") < 0) { rel(&vx); rel(&vo); return NULL; }
    ctx_init(&cx);
    st = sl_bst_fit_tail(&cx, n, (const double *) vx.buf, prob, left, regel, (double *) vo.buf, &meth, &ne,
                         (unsigned char *) vm.buf, &code);
    rel(&vx); rel(&vo); rel(&vm);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iLi)", meth, (long long) ne, code);
}

/* slc_bst_tail_info(x, prob, art, both, regel, out_l, out_r, mask_l, mask_r, bulk) -> (meth_l, meth_r, ne_l, ne_r, code,
 * seite) */
static PyObject *slc_bst_tail_info(PyObject *self, PyObject *args)
{
    PyObject *x, *ol, *orr, *ml, *mr, *bk;
    double prob;
    int art, both, regel, meth[2] = {0, 0}, code = 0, seite = 0, st;
    int64_t ne[2] = {0, 0};
    Py_buffer vx = {}, vol = {}, vor = {}, vml = {}, vmr = {}, vbk = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdiiiOOOOO", &x, &prob, &art, &both, &regel, &ol, &orr, &ml, &mr, &bk)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    if (DBUF(ol, &vol, 1, 3, "out_l") < 0) { rel(&vx); return NULL; }
    if (DBUF(orr, &vor, 1, 3, "out_r") < 0) { rel(&vx); rel(&vol); return NULL; }
    if (BBUF(ml, &vml, n, "mask_l") < 0) { rel(&vx); rel(&vol); rel(&vor); return NULL; }
    if (BBUF(mr, &vmr, n, "mask_r") < 0) { rel(&vx); rel(&vol); rel(&vor); rel(&vml); return NULL; }
    if (BBUF(bk, &vbk, n, "bulk") < 0) { rel(&vx); rel(&vol); rel(&vor); rel(&vml); rel(&vmr); return NULL; }
    ctx_init(&cx);
    st = sl_bst_tail_info(&cx, n, (const double *) vx.buf, prob, art, both, regel, (double *) vol.buf, (double *) vor.buf,
                          meth, ne, (unsigned char *) vml.buf, (unsigned char *) vmr.buf, (unsigned char *) vbk.buf, &code,
                          &seite);
    rel(&vx); rel(&vol); rel(&vor); rel(&vml); rel(&vmr); rel(&vbk);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iiLLii)", meth[0], meth[1], (long long) ne[0], (long long) ne[1], code, seite);
}

/* slc_bst_regime_info(x, day | None, window, K, vol, reg int32, P) -> None */
static PyObject *slc_bst_regime_info(PyObject *self, PyObject *args)
{
    PyObject *x, *day, *vol, *reg, *P;
    double window;
    int K, st;
    Py_buffer vx = {}, vd = {}, vv = {}, vr = {}, vp = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOdiOOO", &x, &day, &window, &K, &vol, &reg, &P)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    if (hull_buf(day, &vd, 0, 8, "d", n, "day", 1) < 0) { rel(&vx); return NULL; }
    if (DBUF(vol, &vv, 1, n, "vol") < 0) { rel(&vx); rel(&vd); return NULL; }
    if (hull_buf(reg, &vr, 1, 4, "il", n, "reg", 0) < 0) { rel(&vx); rel(&vd); rel(&vv); return NULL; }
    if (DBUF(P, &vp, 1, (Py_ssize_t) (K > 0 ? K : 0) * (K > 0 ? K : 0), "P") < 0) {
        rel(&vx); rel(&vd); rel(&vv); rel(&vr); return NULL;
    }
    ctx_init(&cx);
    st = sl_bst_regime_info(&cx, n, (const double *) vx.buf, day == Py_None ? NULL : (const double *) vd.buf, window, K,
                            (double *) vv.buf, (int32_t *) vr.buf, (double *) vp.buf);
    rel(&vx); rel(&vd); rel(&vv); rel(&vr); rel(&vp);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_bst_ms_info(ex, reg int32, s2, om, al, be, ga, P, ar_gm, tvtp, unc_regel, mu, phi, lam, unc, delta, z, stat,
 * pool_n int64) -> None */
static PyObject *slc_bst_ms_info(PyObject *self, PyObject *args)
{
    PyObject *in[8], *o[7], *pn;
    int ar, tv, ur, st, k;
    Py_buffer vi[8] = {}, vo[7] = {}, vp = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOOOOiiiOOOOOOOO", &in[0], &in[1], &in[2], &in[3], &in[4], &in[5], &in[6], &in[7],
                          &ar, &tv, &ur, &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &pn))
        return NULL;
    if (DBUF(in[0], &vi[0], 0, -1, "ex") < 0) return NULL;
    const Py_ssize_t n = vi[0].len / 8;
    if (DBUF(in[3], &vi[3], 0, -1, "om") < 0) { rel(&vi[0]); return NULL; }
    const Py_ssize_t K = vi[3].len / 8;
    const Py_ssize_t li[8] = {n, n, n, K, K, K, K, K * K}, lo[7] = {K, K, K, K, K * K, n, K};
    int ok = 1;
    if (hull_buf(in[1], &vi[1], 0, 4, "il", n, "reg", 0) < 0) ok = 0;
    for (k = 2; ok && k < 8; k++) if (k != 3 && DBUF(in[k], &vi[k], 0, li[k], "ms_info") < 0) ok = 0;
    for (k = 0; ok && k < 7; k++) if (DBUF(o[k], &vo[k], 1, lo[k], "ms_info") < 0) ok = 0;
    if (ok && hull_buf(pn, &vp, 1, 8, "lq", K, "pool_n", 0) < 0) ok = 0;
    if (!ok) {
        for (k = 0; k < 8; k++) if (vi[k].obj) rel(&vi[k]);
        for (k = 0; k < 7; k++) if (vo[k].obj) rel(&vo[k]);
        if (vp.obj) rel(&vp);
        return NULL;
    }
    ctx_init(&cx);
    st = sl_bst_ms_info(&cx, n, (int) K, (const double *) vi[0].buf, (const int32_t *) vi[1].buf, (const double *) vi[2].buf,
                        (const double *) vi[3].buf, (const double *) vi[4].buf, (const double *) vi[5].buf,
                        (const double *) vi[6].buf, (const double *) vi[7].buf, ar, tv, ur, (double *) vo[0].buf,
                        (double *) vo[1].buf, (double *) vo[2].buf, (double *) vo[3].buf, (double *) vo[4].buf,
                        (double *) vo[5].buf, (double *) vo[6].buf, (int64_t *) vp.buf);
    for (k = 0; k < 8; k++) rel(&vi[k]);
    for (k = 0; k < 7; k++) rel(&vo[k]);
    rel(&vp);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_bst_richtung(metric, regel = 0) -> 1 (kleiner ist besser), 0 oder seit 1.6.7 mit regel 1 auch 2 (neutral) */
static PyObject *slc_bst_richtung(PyObject *self, PyObject *args)
{
    const char *m;
    int regel = 0;
    (void) self;
    if (!PyArg_ParseTuple(args, "s|i", &m, &regel)) return NULL;
    return PyLong_FromLong(sl_bst_richtung(m, regel));
}

PyMethodDef simlev_ext_slc_bst_methods[] = {
    {"slc_bst_ess_alloc", slc_bst_ess_alloc, METH_VARARGS, "slc_bst_ess_alloc(ess, group, budget, nv, wa, ns, total, weight) -> n_zero"},
    {"slc_bst_fit_tail", slc_bst_fit_tail, METH_VARARGS, "slc_bst_fit_tail(x, prob, left, regel, out, mask) -> (method, ne, code)"},
    {"slc_bst_tail_info", slc_bst_tail_info, METH_VARARGS, "slc_bst_tail_info(x, prob, art, both, regel, out_l, out_r, mask_l, mask_r, bulk) -> (meth_l, meth_r, ne_l, ne_r, code, seite)"},
    {"slc_bst_regime_info", slc_bst_regime_info, METH_VARARGS, "slc_bst_regime_info(x, day, window, K, vol, reg, P)"},
    {"slc_bst_ms_info", slc_bst_ms_info, METH_VARARGS, "slc_bst_ms_info(ex, reg, s2, om, al, be, ga, P, ar_gm, tvtp, unc_regel, mu, phi, lam, unc, delta, z, stat, pool_n)"},
    {"slc_bst_richtung", slc_bst_richtung, METH_VARARGS, "slc_bst_richtung(metric) -> 1 = kleiner ist besser"},
    {NULL, NULL, 0, NULL}};

}  /* extern "C" */

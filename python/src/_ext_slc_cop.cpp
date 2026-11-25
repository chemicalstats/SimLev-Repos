/*
 * python/src/_ext_slc_cop.cpp -- Huellen der bivariaten Copula-Familien (seit 1.6.6; core/slc_cop.h)
 *
 * Auswertung (slc_cop_eval), Summe der Log-Dichte (slc_cop_loglik), Kendalls tau und zurueck (slc_cop_tau,
 * slc_cop_tau_par), Tail-Koeffizienten (slc_cop_tail), Anpassung (slc_cop_fit), Auswahl (slc_cop_select) und
 * Unabhaengigkeitstest (slc_cop_indep_test); Aufrufer simlev/dependence.py. Seit 1.6.6 (core/slc_vine.h):
 * Vine-Anpassung (slc_vine_fit), Ziehreihenfolge (slc_vine_order), Simulation (slc_vine_sim); Aufrufer simlev/vine.py
 * und simlev/scenarios.py. Die Python-Seite prueft die Eingaben und baut die Ergebnisobjekte. Gegenstuecke:
 * r/src/cop_r.cpp, julia/src/slib_cop.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_cop.h"
#include "core/slc_vine.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static int fbuf(PyObject *o, Py_buffer *v, int writable, const char *what)
{ return hull_buf(o, v, writable, 8, "d", -1, what, 0); }

/* slc_cop_eval(fam, rot, par (2), u, v, what, nthreads, out) -> flag */
static PyObject *slc_cop_eval(PyObject *self, PyObject *args)
{
    PyObject *par, *u, *v, *out;
    int fam, rot, what, nt, st, flag = 0;
    Py_buffer bp, bu, bv, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOOiiO", &fam, &rot, &par, &u, &v, &what, &nt, &out)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bp); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bp); rel(&bu); return NULL; }
    if (fbuf(out, &bo, 1, "out (float64)") < 0) { rel(&bp); rel(&bu); rel(&bv); return NULL; }
    if (N(bu) != N(bv) || N(bu) != N(bo)) {
        rel(&bp); rel(&bu); rel(&bv); rel(&bo);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_eval Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_cop_eval(&cx, fam, rot, (const double *) bp.buf, N(bu), (const double *) bu.buf, (const double *) bv.buf,
                     what, nt, (double *) bo.buf, &flag);
    rel(&bp); rel(&bu); rel(&bv); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(flag);
}

/* slc_cop_loglik(fam, rot, par, u, v, nthreads) -> Summe */
static PyObject *slc_cop_loglik(PyObject *self, PyObject *args)
{
    PyObject *par, *u, *v;
    int fam, rot, nt, st;
    double ll = 0;
    Py_buffer bp, bu, bv;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOOi", &fam, &rot, &par, &u, &v, &nt)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bp); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bp); rel(&bu); return NULL; }
    if (N(bu) != N(bv)) {
        rel(&bp); rel(&bu); rel(&bv);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_loglik Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_cop_loglik(&cx, fam, rot, (const double *) bp.buf, N(bu), (const double *) bu.buf, (const double *) bv.buf,
                       nt, &ll);
    rel(&bp); rel(&bu); rel(&bv);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ll);
}

/* slc_cop_tau(fam, rot, par) -> tau */
static PyObject *slc_cop_tau(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double t = 0;
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiO", &fam, &rot, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tau(&cx, fam, rot, (const double *) bp.buf, &t);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(t);
}

/* slc_cop_tau_par(fam, rot, tau, par) -> erster Parameter */
static PyObject *slc_cop_tau_par(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double tau, p = 0;
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iidO", &fam, &rot, &tau, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tau_par(&cx, fam, rot, tau, (const double *) bp.buf, &p);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(p);
}

/* slc_cop_tail(fam, rot, par) -> (unten, oben) */
static PyObject *slc_cop_tail(PyObject *self, PyObject *args)
{
    PyObject *par;
    int fam, rot, st;
    double lam[2] = {0, 0};
    Py_buffer bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiO", &fam, &rot, &par)) return NULL;
    if (hull_buf(par, &bp, 0, 8, "d", 2, "par (float64, 2)", 0) < 0) return NULL;
    ctx_init(&cx);
    st = sl_cop_tail(&cx, fam, rot, (const double *) bp.buf, lam);
    rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dd)", lam[0], lam[1]);
}

/* slc_cop_fit(fam, rot, u, v, nthreads, res (SL_COP_R_LEN + 2)[, opt]): Ergebnisfelder und Tail-Koeffizienten; opt =
 * Schalter SL_COP_FIT_* (seit 1.6.7, Standard 0) */
static PyObject *slc_cop_fit(PyObject *self, PyObject *args)
{
    PyObject *u, *v, *res;
    int fam, rot, nt, st, opt = 0;
    Py_buffer bu, bv, br;
    sl_ctx cx;
    double *r;
    (void) self;
    if (!PyArg_ParseTuple(args, "iiOOiO|i", &fam, &rot, &u, &v, &nt, &res, &opt)) return NULL;
    if (fbuf(u, &bu, 0, "u (float64)") < 0) return NULL;
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bu); return NULL; }
    if (hull_buf(res, &br, 1, 8, "d", SL_COP_R_LEN + 2, "res (float64)", 0) < 0) { rel(&bu); rel(&bv); return NULL; }
    if (N(bu) != N(bv)) {
        rel(&bu); rel(&bv); rel(&br);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_fit Laengen");
        return NULL;
    }
    r = (double *) br.buf;
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;   /* Strg-C schon während der Schätzung */
    Py_BEGIN_ALLOW_THREADS
    st = sl_cop_fit(&cx, fam, rot, opt, N(bu), (const double *) bu.buf, (const double *) bv.buf, nt, r);
    if (st == SL_OK) {
        double p[2];
        p[0] = r[SL_COP_R_PAR1]; p[1] = r[SL_COP_R_PAR2];
        if (sl_cop_npar(fam) == 0) r[SL_COP_R_LEN] = r[SL_COP_R_LEN + 1] = 0.0;
        else st = sl_cop_tail(&cx, fam, rot, p, r + SL_COP_R_LEN);
    }
    Py_END_ALLOW_THREADS
    rel(&bu); rel(&bv); rel(&br);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_cop_select(fam (int32), rot (int32), crit, u, v, nthreads, res (nc x SL_COP_R_LEN, zeilenweise)) -> best (0-basiert) */
static PyObject *slc_cop_select(PyObject *self, PyObject *args)
{
    PyObject *fam, *rot, *u, *v, *res;
    int crit, nt, st, best = -1;
    Py_buffer bf, bo, bu, bv, br;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOiO", &fam, &rot, &crit, &u, &v, &nt, &res)) return NULL;
    if (hull_buf(fam, &bf, 0, 4, "i", -1, "fam (int32)", 0) < 0) return NULL;
    if (hull_buf(rot, &bo, 0, 4, "i", N(bf), "rot (int32)", 0) < 0) { rel(&bf); return NULL; }
    if (fbuf(u, &bu, 0, "u (float64)") < 0) { rel(&bf); rel(&bo); return NULL; }
    if (fbuf(v, &bv, 0, "v (float64)") < 0) { rel(&bf); rel(&bo); rel(&bu); return NULL; }
    if (hull_buf(res, &br, 1, 8, "d", N(bf) * SL_COP_R_LEN, "res (float64)", 0) < 0) {
        rel(&bf); rel(&bo); rel(&bu); rel(&bv); return NULL;
    }
    if (N(bu) != N(bv)) {
        rel(&bf); rel(&bo); rel(&bu); rel(&bv); rel(&br);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: cop_select Laengen");
        return NULL;
    }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_cop_select(&cx, (int) N(bf), (const int *) bf.buf, (const int *) bo.buf, crit, N(bu), (const double *) bu.buf,
                       (const double *) bv.buf, nt, (double *) br.buf, &best);
    Py_END_ALLOW_THREADS
    rel(&bf); rel(&bo); rel(&bu); rel(&bv); rel(&br);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(best);
}

/* slc_cop_indep_test(n, tau) -> (stat, p) */
static PyObject *slc_cop_indep_test(PyObject *self, PyObject *args)
{
    long long n;
    double tau, s, p;
    (void) self;
    if (!PyArg_ParseTuple(args, "Ld", &n, &tau)) return NULL;
    sl_cop_indep_test((int64_t) n, tau, &s, &p);
    return Py_BuildValue("(dd)", s, p);
}

/* ── Vine-Copulas (seit 1.6.6) ── */

static int ibuf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t len, const char *what, int opt)
{ return hull_buf(o, v, writable, 4, "i", len, what, opt); }

/* slc_vine_fit(U (d x n zeilenweise), n, d, cfam, crot, structure, trunc, crit, level, order|None, nthreads,
 *              M, EI, EG, ED, TM, INFO) */
static PyObject *slc_vine_fit(PyObject *self, PyObject *args)
{
    PyObject *U, *cf, *cr, *ord, *M, *EI, *EG, *ED, *TM, *INF;
    long long n;
    int d, structure, trunc, crit, nt, st, ne, gmax;
    double level;
    Py_buffer bU, bf, br, bo, bM, bEI, bEG, bED, bTM, bI;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOOiiidOiOOOOOO", &U, &n, &d, &cf, &cr, &structure, &trunc, &crit, &level, &ord, &nt,
                          &M, &EI, &EG, &ED, &TM, &INF)) return NULL;
    if (d < 2 || n < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_fit d, n"); return NULL; }
    ne = d * (d - 1) / 2; gmax = d - 2 > 1 ? d - 2 : 1;
    memset(&bU, 0, sizeof bU); memset(&bf, 0, sizeof bf); memset(&br, 0, sizeof br); memset(&bo, 0, sizeof bo);
    memset(&bM, 0, sizeof bM); memset(&bEI, 0, sizeof bEI); memset(&bEG, 0, sizeof bEG); memset(&bED, 0, sizeof bED);
    memset(&bTM, 0, sizeof bTM); memset(&bI, 0, sizeof bI);
    if (hull_buf(U, &bU, 0, 8, "d", (Py_ssize_t) (n * d), "U (float64)", 0) < 0 ||
        ibuf(cf, &bf, 0, -1, "cfam (int32)", 0) < 0 || ibuf(cr, &br, 0, -1, "crot (int32)", 0) < 0 ||
        ibuf(ord, &bo, 0, d, "order (int32)", 1) < 0 || ibuf(M, &bM, 1, (Py_ssize_t) d * d, "M (int32)", 0) < 0 ||
        ibuf(EI, &bEI, 1, (Py_ssize_t) ne * SL_VINE_I_LEN, "EI (int32)", 0) < 0 ||
        ibuf(EG, &bEG, 1, (Py_ssize_t) ne * gmax, "EG (int32)", 0) < 0 ||
        hull_buf(ED, &bED, 1, 8, "d", (Py_ssize_t) ne * SL_VINE_D_LEN, "ED (float64)", 0) < 0 ||
        hull_buf(TM, &bTM, 1, 8, "d", (Py_ssize_t) d * d, "TM (float64)", 0) < 0 || ibuf(INF, &bI, 1, 2, "INFO (int32)", 0) < 0) {
        rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
        return NULL;
    }
    if (N(bf) != N(br)) {
        rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
        PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_fit cfam, crot");
        return NULL;
    }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_vine_fit(&cx, (int64_t) n, d, (const double *) bU.buf, (int) (bf.len / 4), (const int *) bf.buf,
                     (const int *) br.buf, structure, trunc, crit, level, bo.obj ? (const int *) bo.buf : NULL, nt,
                     (int *) bM.buf, (int *) bEI.buf, (int *) bEG.buf, (double *) bED.buf, (double *) bTM.buf,
                     (int *) bI.buf);
    Py_END_ALLOW_THREADS
    rel(&bU); rel(&bf); rel(&br); rel(&bo); rel(&bM); rel(&bEI); rel(&bEG); rel(&bED); rel(&bTM); rel(&bI);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_vine_order(M, d, s_idx, s_lo, s_hi, out) */
static PyObject *slc_vine_order(PyObject *self, PyObject *args)
{
    PyObject *M, *si, *sl, *sh, *out;
    int d, st;
    Py_buffer bM, bs, bl, bh, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOO", &M, &d, &si, &sl, &sh, &out)) return NULL;
    memset(&bM, 0, sizeof bM); memset(&bs, 0, sizeof bs); memset(&bl, 0, sizeof bl); memset(&bh, 0, sizeof bh);
    memset(&bo, 0, sizeof bo);
    if (ibuf(M, &bM, 0, (Py_ssize_t) d * d, "M (int32)", 0) < 0 || ibuf(si, &bs, 0, -1, "s_idx (int32)", 0) < 0 ||
        fbuf(sl, &bl, 0, "s_lo (float64)") < 0 || fbuf(sh, &bh, 0, "s_hi (float64)") < 0 ||
        ibuf(out, &bo, 1, d, "out (int32)", 0) < 0 || N(bl) != bs.len / 4 || N(bh) != bs.len / 4) {
        rel(&bM); rel(&bs); rel(&bl); rel(&bh); rel(&bo);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_order Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_vine_order(&cx, d, (const int *) bM.buf, (int) (bs.len / 4), (const int *) bs.buf, (const double *) bl.buf,
                       (const double *) bh.buf, (int *) bo.buf);
    rel(&bM); rel(&bs); rel(&bl); rel(&bh); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_vine_sim(state, M, d, var1, var2, fam, rot, par (ne x 2 zeilenweise), N, s_idx, s_lo, s_hi, nthreads, U (d x N
 *              zeilenweise)) -> (hits, drawn, flag) */
static PyObject *slc_vine_sim(PyObject *self, PyObject *args)
{
    PyObject *S, *M, *v1, *v2, *fa, *ro, *pa, *si, *sl, *sh, *U;
    long long nn;
    int d, nt, st, ne, flag = 0;
    int64_t hits = 0;
    double drawn = 0;
    sl_rng r;
    Py_buffer bS, bM, b1, b2, bf, br, bp, bs, bl, bh, bU;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOOOOLOOOiO", &S, &M, &d, &v1, &v2, &fa, &ro, &pa, &nn, &si, &sl, &sh, &nt, &U)) return NULL;
    if (d < 2 || nn < 0) { PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_sim d, N"); return NULL; }
    ne = d * (d - 1) / 2;
    memset(&bS, 0, sizeof bS); memset(&bM, 0, sizeof bM); memset(&b1, 0, sizeof b1); memset(&b2, 0, sizeof b2);
    memset(&bf, 0, sizeof bf); memset(&br, 0, sizeof br); memset(&bp, 0, sizeof bp); memset(&bs, 0, sizeof bs);
    memset(&bl, 0, sizeof bl); memset(&bh, 0, sizeof bh); memset(&bU, 0, sizeof bU);
    if (PyObject_GetBuffer(S, &bS, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return NULL;
    if (bS.len != 32) { rel(&bS); PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben"); return NULL; }
    if (ibuf(M, &bM, 0, (Py_ssize_t) d * d, "M (int32)", 0) < 0 || ibuf(v1, &b1, 0, ne, "var1 (int32)", 0) < 0 ||
        ibuf(v2, &b2, 0, ne, "var2 (int32)", 0) < 0 || ibuf(fa, &bf, 0, ne, "fam (int32)", 0) < 0 ||
        ibuf(ro, &br, 0, ne, "rot (int32)", 0) < 0 ||
        hull_buf(pa, &bp, 0, 8, "d", (Py_ssize_t) ne * 2, "par (float64)", 0) < 0 ||
        ibuf(si, &bs, 0, -1, "s_idx (int32)", 0) < 0 || fbuf(sl, &bl, 0, "s_lo (float64)") < 0 ||
        fbuf(sh, &bh, 0, "s_hi (float64)") < 0 ||
        hull_buf(U, &bU, 1, 8, "d", (Py_ssize_t) (nn * d), "U (float64)", 0) < 0 || N(bl) != bs.len / 4 || N(bh) != bs.len / 4) {
        rel(&bS); rel(&bM); rel(&b1); rel(&b2); rel(&bf); rel(&br); rel(&bp); rel(&bs); rel(&bl); rel(&bh); rel(&bU);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "interner Fehler: vine_sim Laengen");
        return NULL;
    }
    memcpy(r.s, bS.buf, 32);
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_vine_sim(&cx, d, (const int *) bM.buf, (const int *) b1.buf, (const int *) b2.buf, (const int *) bf.buf,
                     (const int *) br.buf, (const double *) bp.buf, &r, (int64_t) nn, (int) (bs.len / 4),
                     (const int *) bs.buf, (const double *) bl.buf, (const double *) bh.buf, nt, (double *) bU.buf, &hits,
                     &drawn, &flag);
    Py_END_ALLOW_THREADS
    if (st == SL_OK) memcpy(bS.buf, r.s, 32);
    rel(&bS); rel(&bM); rel(&b1); rel(&b2); rel(&bf); rel(&br); rel(&bp); rel(&bs); rel(&bl); rel(&bh); rel(&bU);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ldi)", (long long) hits, drawn, flag);
}

PyMethodDef simlev_ext_slc_cop_methods[] = {
    {"slc_cop_eval", slc_cop_eval, METH_VARARGS, "slc_cop_eval(fam, rot, par, u, v, what, nthreads, out) -> flag"},
    {"slc_cop_loglik", slc_cop_loglik, METH_VARARGS, "slc_cop_loglik(fam, rot, par, u, v, nthreads) -> Summe der Log-Dichte"},
    {"slc_cop_tau", slc_cop_tau, METH_VARARGS, "slc_cop_tau(fam, rot, par) -> Kendalls tau"},
    {"slc_cop_tau_par", slc_cop_tau_par, METH_VARARGS, "slc_cop_tau_par(fam, rot, tau, par) -> erster Parameter"},
    {"slc_cop_tail", slc_cop_tail, METH_VARARGS, "slc_cop_tail(fam, rot, par) -> (unten, oben)"},
    {"slc_cop_fit", slc_cop_fit, METH_VARARGS, "slc_cop_fit(fam, rot, u, v, nthreads, res[, opt])"},
    {"slc_cop_select", slc_cop_select, METH_VARARGS, "slc_cop_select(fam, rot, crit, u, v, nthreads, res) -> best"},
    {"slc_cop_indep_test", slc_cop_indep_test, METH_VARARGS, "slc_cop_indep_test(n, tau) -> (stat, p)"},
    {"slc_vine_fit", slc_vine_fit, METH_VARARGS, "slc_vine_fit(U, n, d, cfam, crot, structure, trunc, crit, level, order, nthreads, M, EI, EG, ED, TM, INFO)"},
    {"slc_vine_order", slc_vine_order, METH_VARARGS, "slc_vine_order(M, d, s_idx, s_lo, s_hi, out)"},
    {"slc_vine_sim", slc_vine_sim, METH_VARARGS, "slc_vine_sim(state, M, d, var1, var2, fam, rot, par, N, s_idx, s_lo, s_hi, nthreads, U) -> (hits, drawn, flag)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

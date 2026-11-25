/*
 * src/_ext_slc_dep.cpp -- Huellen der Kennzahlen von Abhaengigkeit und Szenarien (seit 1.6.7; core/slc_dep.h,
 * core/slc_scen.h)
 *
 * tail_dependence, _tail_dep_core, _dep_regimes, _dep_reg_cor, dependence_analysis, dependence_validate
 * (simlev/dependence.py), scenario_crisis, scenario_copula und scenario_entropy_pooling (simlev/scenarios.py). Felder als float64 (Matrizen
 * flach in Spaltenfolge), int32, int64 bzw. uint8; Ausgaben in vom Aufrufer angelegte numpy-Felder. Zufall nur in
 * slc_dep_boot und slc_scen_cop_draw: Zustand (bytearray, 32 Byte) wird nur bei Erfolg zurueckgeschrieben; Anpassung
 * und Ziehung von scenario_copula ohne GIL mit Abbruchpruefung (py_interrupted_nogil). Die Python-Seite prueft die
 * Eingaben und setzt Namen und Texte. Gegenstuecke: r/src/dep_r.cpp, julia/src/slib_dep.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_dep.h"
#include "core/slc_scen.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }

/* slc_dep_tail(x, y, u | None, v | None, nf, p, regel, out (6 np)) -> (m, code) */
static PyObject *slc_dep_tail(PyObject *self, PyObject *args)
{
    PyObject *o[6], *out;
    double nf;
    int regel, st, code = 0;
    int64_t m = 0;
    Py_buffer b[7] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOdOiO", &o[0], &o[1], &o[2], &o[3], &nf, &o[4], &regel, &out)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = DBUF(o[1], &b[1], 0, n, "y");
    const int mit = o[2] != Py_None;
    if (r == 0 && mit) r = DBUF(o[2], &b[2], 0, n, "u");
    if (r == 0 && mit) r = DBUF(o[3], &b[3], 0, n, "v");
    if (r == 0) r = DBUF(o[4], &b[4], 0, -1, "p");
    if (r == 0) r = DBUF(out, &b[5], 1, 6 * (b[4].len / 8), "out");
    if (r < 0) { rel_n(b, 7); return NULL; }
    ctx_init(&cx);
    st = sl_dep_tail(&cx, n, (const double *) b[0].buf, (const double *) b[1].buf, mit ? (const double *) b[2].buf : NULL,
                     mit ? (const double *) b[3].buf : NULL, nf, b[4].len / 8, (const double *) b[4].buf, regel,
                     (double *) b[5].buf, &m, &code);
    rel_n(b, 7);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) m, code);
}

/* slc_dep_regime_breaks(cv, k, br (k)) -> nbr */
static PyObject *slc_dep_regime_breaks(PyObject *self, PyObject *args)
{
    PyObject *c, *o;
    int k, st, nb = 0;
    Py_buffer b[2] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &c, &k, &o)) return NULL;
    if (k < 1) { PyErr_SetString(PyExc_ValueError, "interner Fehler: dep_regime_breaks k"); return NULL; }
    if (DBUF(c, &b[0], 0, -1, "cv") < 0) return NULL;
    if (DBUF(o, &b[1], 1, k, "br") < 0) { rel(&b[0]); return NULL; }
    ctx_init(&cx);
    st = sl_dep_regime_breaks(&cx, b[0].len / 8, (const double *) b[0].buf, k, (double *) b[1].buf, &nb);
    rel_n(b, 2);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(nb);
}

/* slc_dep_regime_cor(X, n, d, reg int32, nlev, pi int32, pj int32, rank, out (npair nlev)) */
static PyObject *slc_dep_regime_cor(PyObject *self, PyObject *args)
{
    PyObject *o[4], *out;
    long long n, d;
    int nlev, rank, st;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOiOOpO", &o[0], &n, &d, &o[1], &nlev, &o[2], &o[3], &rank, &out)) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = IBUF(o[1], &b[1], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "pi");
    const Py_ssize_t np = b[2].len / 4;
    if (r == 0) r = IBUF(o[3], &b[3], 0, np, "pj");
    if (r == 0) r = DBUF(out, &b[4], 1, np * nlev, "out");
    if (r < 0) { rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    st = sl_dep_regime_cor(&cx, n, d, (const double *) b[0].buf, (const int32_t *) b[1].buf, nlev, np,
                           (const int32_t *) b[2].buf, (const int32_t *) b[3].buf, rank, (double *) b[4].buf);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_cond_stats(X, n, d, cv, reg int32, nlev, pi, pj, ppy, tail_q, regel, out (10 npair nlev), mean_state (nlev),
 * warn int32 (npair nlev)) */
static PyObject *slc_dep_cond_stats(PyObject *self, PyObject *args)
{
    PyObject *o[5], *out[3];
    long long n, d;
    int nlev, regel, st;
    double ppy, tq;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOOiOOddiOOO", &o[0], &n, &d, &o[1], &o[2], &nlev, &o[3], &o[4], &ppy, &tq, &regel,
                          &out[0], &out[1], &out[2])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "cv");
    if (r == 0) r = IBUF(o[2], &b[2], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[3], &b[3], 0, -1, "pi");
    const Py_ssize_t np = b[3].len / 4;
    if (r == 0) r = IBUF(o[4], &b[4], 0, np, "pj");
    if (r == 0) r = DBUF(out[0], &b[5], 1, 10 * np * nlev, "out");
    if (r == 0) r = DBUF(out[1], &b[6], 1, nlev, "mean_state");
    if (r == 0) r = IBUF(out[2], &b[7], 1, np * nlev, "warn");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_dep_cond_stats(&cx, n, d, (const double *) b[0].buf, (const double *) b[1].buf, (const int32_t *) b[2].buf,
                           nlev, np, (const int32_t *) b[3].buf, (const int32_t *) b[4].buf, ppy, tq, regel,
                           (double *) b[5].buf, (double *) b[6].buf, (int *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_boot(state, X, n, d, reg int32, nlev, pi, pj, B, block, cs (10 npair nlev), regel, ci (2 npair nlev),
 * dif (8 npair), nfin int64 (2 npair)) */
static PyObject *slc_dep_boot(PyObject *self, PyObject *args)
{
    PyObject *s, *o[5], *out[3];
    long long n, d, B;
    int nlev, regel, st;
    double block;
    Py_buffer vs = {}, b[8] = {};
    sl_rng rr;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLLOiOOLdOiOOO", &s, &o[0], &n, &d, &o[1], &nlev, &o[2], &o[3], &B, &block, &o[4],
                          &regel, &out[0], &out[1], &out[2])) return NULL;
    if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
    memcpy(rr.s, vs.buf, 32);
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = IBUF(o[1], &b[1], 0, (Py_ssize_t) n, "reg");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "pi");
    const Py_ssize_t np = b[2].len / 4;
    if (r == 0) r = IBUF(o[3], &b[3], 0, np, "pj");
    if (r == 0) r = DBUF(out[0], &b[4], 1, 2 * np * nlev, "ci");
    if (r == 0) r = DBUF(out[1], &b[5], 1, 8 * np, "dif");
    if (r == 0) r = LBUF(out[2], &b[6], 1, 2 * np, "nfin");
    if (r == 0) r = DBUF(o[4], &b[7], 0, 10 * np * nlev, "cs");
    if (r < 0) { rel(&vs); rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_dep_boot(&cx, &rr, n, d, (const double *) b[0].buf, (const int32_t *) b[1].buf, nlev, np,
                     (const int32_t *) b[2].buf, (const int32_t *) b[3].buf, B, block, (const double *) b[7].buf, regel,
                     (double *) b[4].buf, (double *) b[5].buf, (int64_t *) b[6].buf);
    if (st == SL_OK) memcpy(vs.buf, rr.s, 32);
    rel(&vs); rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_basis(X, n, d, day, window, q, regel, C (3 d d), sd0 int32 (3), tail (6 npair nq), ptab ((3 + 2 nq) npair))
 * -> (ppy, window) */
static PyObject *slc_dep_basis(PyObject *self, PyObject *args)
{
    PyObject *o[3], *out[4];
    long long n, d;
    int regel, st;
    double w, ppy = 0, win = 0;
    Py_buffer b[7] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOdOiOOOO", &o[0], &n, &d, &o[1], &w, &o[2], &regel, &out[0], &out[1], &out[2],
                          &out[3])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * d), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "day");
    if (r == 0) r = DBUF(o[2], &b[2], 0, -1, "q");
    const Py_ssize_t nq = b[2].len / 8, np = (Py_ssize_t) (d * (d - 1) / 2);
    if (r == 0) r = DBUF(out[0], &b[3], 1, (Py_ssize_t) (3 * d * d), "C");
    if (r == 0) r = IBUF(out[1], &b[4], 1, 3, "sd0");
    if (r == 0) r = DBUF(out[2], &b[5], 1, 6 * np * nq, "tail");
    if (r == 0) r = DBUF(out[3], &b[6], 1, (3 + 2 * nq) * np, "ptab");
    if (r < 0) { rel_n(b, 7); return NULL; }
    ctx_init(&cx);
    st = sl_dep_basis(&cx, n, d, (const double *) b[0].buf, (const double *) b[1].buf, w, nq, (const double *) b[2].buf,
                      regel, &ppy, &win, (double *) b[3].buf, (int *) b[4].buf, (double *) b[5].buf, (double *) b[6].buf);
    rel_n(b, 7);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dd)", ppy, win);
}

/* slc_dep_pair_stats(L, n, d, agg, q, regel, out (5 npair), warn int32 (npair)) -> (code, wo) */
static PyObject *slc_dep_pair_stats(PyObject *self, PyObject *args)
{
    PyObject *l, *out, *w;
    long long n, d, agg;
    double q;
    int regel, st, code = 0;
    int64_t wo = 0;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLLdiOO", &l, &n, &d, &agg, &q, &regel, &out, &w)) return NULL;
    const Py_ssize_t np = (Py_ssize_t) (d * (d - 1) / 2);
    int r = DBUF(l, &b[0], 0, (Py_ssize_t) (n * d), "L");
    if (r == 0) r = DBUF(out, &b[1], 1, 5 * np, "out");
    if (r == 0) r = IBUF(w, &b[2], 1, np, "warn");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    st = sl_dep_pair_stats(&cx, n, d, (const double *) b[0].buf, agg, q, regel, (double *) b[1].buf, &code, &wo,
                           (int *) b[2].buf);
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iL)", code, (long long) wo);
}

/* slc_dep_path_pick(npath, max_paths, regel, idx int32 | None) -> m */
static PyObject *slc_dep_path_pick(PyObject *self, PyObject *args)
{
    PyObject *o;
    long long np;
    double mp;
    int regel, st;
    int64_t m = 0;
    Py_buffer b = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "LdiO", &np, &mp, &regel, &o)) return NULL;
    if (o != Py_None && IBUF(o, &b, 1, -1, "idx") < 0) return NULL;
    ctx_init(&cx);
    st = sl_dep_path_pick(&cx, np, mp, regel, o == Py_None ? NULL : (int32_t *) b.buf, &m);
    if (st == SL_OK && o != Py_None && m != b.len / 4) st = sl_fail(&cx, SL_EARG, "interner Fehler: dep_path_pick idx");
    rel(&b);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

/* slc_dep_paths_sum(P, nm, np, h, out (4 nm)) */
static PyObject *slc_dep_paths_sum(PyObject *self, PyObject *args)
{
    PyObject *p, *h, *out;
    long long nm, np;
    int st;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOO", &p, &nm, &np, &h, &out)) return NULL;
    int r = DBUF(p, &b[0], 0, (Py_ssize_t) (nm * np), "P");
    if (r == 0) r = DBUF(h, &b[1], 0, (Py_ssize_t) nm, "h");
    if (r == 0) r = DBUF(out, &b[2], 1, (Py_ssize_t) (4 * nm), "out");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    st = sl_dep_paths_sum(&cx, nm, np, (const double *) b[0].buf, (const double *) b[1].buf, (double *) b[2].buf);
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_dep_dcc(Z, n, k, regel, Qb (k k), Rt (n k (k - 1) / 2), flat uint8 (k), ij int32 (2)) -> (code, a, b, nll,
 * loglik_const, lr, p) */
static PyObject *slc_dep_dcc(PyObject *self, PyObject *args)
{
    PyObject *z, *out[4];
    long long n, k;
    int regel, st, code = 0;
    double a = 0, b = 0, nll = 0, te[3];
    Py_buffer bf[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLiOOOO", &z, &n, &k, &regel, &out[0], &out[1], &out[2], &out[3])) return NULL;
    int r = DBUF(z, &bf[0], 0, (Py_ssize_t) (n * k), "Z");
    if (r == 0) r = DBUF(out[0], &bf[1], 1, (Py_ssize_t) (k * k), "Qb");
    if (r == 0) r = DBUF(out[1], &bf[2], 1, (Py_ssize_t) (n * (k * (k - 1) / 2)), "Rt");
    if (r == 0) r = BBUF(out[2], &bf[3], 1, (Py_ssize_t) k, "flat");
    if (r == 0) r = IBUF(out[3], &bf[4], 1, 2, "ij");
    if (r < 0) { rel_n(bf, 5); return NULL; }
    ctx_init(&cx);
    st = sl_dep_dcc(&cx, n, k, (const double *) bf[0].buf, regel, (double *) bf[1].buf, &a, &b, &nll, (double *) bf[2].buf,
                    &code, (unsigned char *) bf[3].buf, (int32_t *) bf[4].buf, te);
    rel_n(bf, 5);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iddd" "ddd)", code, a, b, nll, te[0], te[1], te[2]);
}

/* slc_scen_crisis(P, n, k, day, w, cs, ce, rebalance, ok uint8 (nc), se int32 (2 nc), res ((4 + k) nc)) */
static PyObject *slc_scen_crisis(PyObject *self, PyObject *args)
{
    PyObject *o[5], *out[3];
    long long n, k;
    int reb, st;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOOOOpOOO", &o[0], &n, &k, &o[1], &o[2], &o[3], &o[4], &reb, &out[0], &out[1], &out[2]))
        return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (n * k), "P");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) n, "day");
    if (r == 0) r = DBUF(o[2], &b[2], 0, (Py_ssize_t) k, "w");
    if (r == 0) r = DBUF(o[3], &b[3], 0, -1, "cs");
    const Py_ssize_t nc = b[3].len / 8;
    if (r == 0) r = DBUF(o[4], &b[4], 0, nc, "ce");
    if (r == 0) r = BBUF(out[0], &b[5], 1, nc, "ok");
    if (r == 0) r = IBUF(out[1], &b[6], 1, 2 * nc, "se");
    if (r == 0) r = DBUF(out[2], &b[7], 1, (4 + (Py_ssize_t) k) * nc, "res");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_scen_crisis(&cx, n, k, (const double *) b[0].buf, (const double *) b[1].buf, (const double *) b[2].buf, nc,
                        (const double *) b[3].buf, (const double *) b[4].buf, reb, NULL, (unsigned char *) b[5].buf,
                        (int32_t *) b[6].buf, (double *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_scen_cop_fit(X, T, k, fam, nthreads, R (k k), flat uint8 (k)) -> (nu, korr, rand, sdk) */
static PyObject *slc_scen_cop_fit(PyObject *self, PyObject *args)
{
    PyObject *o, *out[2];
    long long T;
    int k, fam, nt, st, korr = 0, rnd = 0, sdk = 0;
    double nu = 0;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiiiOO", &o, &T, &k, &fam, &nt, &out[0], &out[1])) return NULL;
    int r = DBUF(o, &b[0], 0, (Py_ssize_t) (T * k), "X");
    if (r == 0) r = DBUF(out[0], &b[1], 1, (Py_ssize_t) k * k, "R");
    if (r == 0) r = BBUF(out[1], &b[2], 1, k, "flat");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_scen_cop_fit(&cx, T, k, (const double *) b[0].buf, fam, nt, (double *) b[1].buf, &nu, &korr, &rnd, &sdk,
                         (unsigned char *) b[2].buf);
    Py_END_ALLOW_THREADS
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(diii)", nu, korr, rnd, sdk);
}

/* slc_scen_cop_draw(state, n, k, R (k k), nu, st int32 (ns), lo, hi, nthreads, Z (n k)) -> (hits, drawn) */
static PyObject *slc_scen_cop_draw(PyObject *self, PyObject *args)
{
    PyObject *s, *o[4], *out;
    long long n;
    int k, nt, st;
    int64_t hits = 0;
    double nu, drawn = 0;
    Py_buffer vs = {}, b[5] = {};
    sl_rng rr;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOdOOOiO", &s, &n, &k, &o[0], &nu, &o[1], &o[2], &o[3], &nt, &out)) return NULL;
    if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
    memcpy(rr.s, vs.buf, 32);
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) k * k, "R");
    if (r == 0) r = IBUF(o[1], &b[1], 0, -1, "st");
    const Py_ssize_t ns = b[1].len / 4;
    if (r == 0) r = DBUF(o[2], &b[2], 0, ns, "lo");
    if (r == 0) r = DBUF(o[3], &b[3], 0, ns, "hi");
    if (r == 0) r = DBUF(out, &b[4], 1, (Py_ssize_t) (n * k), "Z");
    if (r < 0) { rel(&vs); rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    cx.interrupted = py_interrupted_nogil;
    Py_BEGIN_ALLOW_THREADS
    st = sl_scen_cop_draw(&cx, &rr, n, k, (const double *) b[0].buf, nu, (int) ns, (const int32_t *) b[1].buf,
                          (const double *) b[2].buf, (const double *) b[3].buf, nt, (double *) b[4].buf, &hits, &drawn);
    Py_END_ALLOW_THREADS
    if (st == SL_OK) memcpy(vs.buf, rr.s, 32);
    rel(&vs); rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ld)", (long long) hits, drawn);
}

/* slc_scen_cop_margins(X, T, k, Z, n, art, nu, nthreads, Y (n k), summ (4 k), C (k k)) -> sd0 */
static PyObject *slc_scen_cop_margins(PyObject *self, PyObject *args)
{
    PyObject *o[2], *out[3];
    long long T, n;
    int k, art, nt, st, sd0 = 0;
    double nu;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOLidiOOO", &o[0], &T, &k, &o[1], &n, &art, &nu, &nt, &out[0], &out[1], &out[2]))
        return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (T * k), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) (n * k), "Z");
    if (r == 0) r = DBUF(out[0], &b[2], 1, (Py_ssize_t) (n * k), "Y");
    if (r == 0) r = DBUF(out[1], &b[3], 1, (Py_ssize_t) 4 * k, "summ");
    if (r == 0) r = DBUF(out[2], &b[4], 1, (Py_ssize_t) k * k, "C");
    if (r < 0) { rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    st = sl_scen_cop_margins(&cx, T, k, (const double *) b[0].buf, n, (const double *) b[1].buf, art, nu, nt,
                             (double *) b[2].buf, (double *) b[3].buf, (double *) b[4].buf, &sd0);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(sd0);
}

/* slc_scen_ep_prep(X, T, K, prior|None, own uint8 (K), ctr (K), p (T), m0 (K), sdc (K), flat uint8 (K)) */
static PyObject *slc_scen_ep_prep(PyObject *self, PyObject *args)
{
    PyObject *o[8];
    long long T;
    int K, st;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOOOOOOO", &o[0], &T, &K, &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &o[7])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (T * K), "X");
    if (r == 0) r = hull_buf(o[1], &b[1], 0, 8, "d", (Py_ssize_t) T, "prior", 1);
    if (r == 0) r = BBUF(o[2], &b[2], 0, K, "own");
    if (r == 0) r = DBUF(o[3], &b[3], 0, K, "ctr");
    if (r == 0) r = DBUF(o[4], &b[4], 1, (Py_ssize_t) T, "p");
    if (r == 0) r = DBUF(o[5], &b[5], 1, K, "m0");
    if (r == 0) r = DBUF(o[6], &b[6], 1, K, "sdc");
    if (r == 0) r = BBUF(o[7], &b[7], 1, K, "flat");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_scen_ep_prep(&cx, T, K, (const double *) b[0].buf, o[1] == Py_None ? NULL : (const double *) b[1].buf,
                         (const unsigned char *) b[2].buf, (const double *) b[3].buf, (double *) b[4].buf,
                         (double *) b[5].buf, (double *) b[6].buf, (unsigned char *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_scen_ep_solve(X, T, K, F, nf, art, j1, j2 (int32, m), c1, c2, val, s1, s2 (m), sg (int32, m), p (T), regel,
 * q (T), viol (m)) -> (vmax, effn, code, conv) */
static PyObject *slc_scen_ep_solve(PyObject *self, PyObject *args)
{
    PyObject *o[15];
    long long T;
    int K, nf, regel, st, code = 0, conv = 0;
    double vmax = 0.0, effn = 0.0;
    Py_buffer b[15] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOiOOOOOOOOOOiOO", &o[0], &T, &K, &o[1], &nf, &o[2], &o[3], &o[4], &o[5], &o[6],
                          &o[7], &o[8], &o[9], &o[10], &o[11], &regel, &o[12], &o[13]))
        return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (T * K), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) (T * nf), "F");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "art");
    const Py_ssize_t m = r == 0 ? b[2].len / 4 : 0;
    if (r == 0) r = IBUF(o[3], &b[3], 0, m, "j1");
    if (r == 0) r = IBUF(o[4], &b[4], 0, m, "j2");
    if (r == 0) r = DBUF(o[5], &b[5], 0, m, "c1");
    if (r == 0) r = DBUF(o[6], &b[6], 0, m, "c2");
    if (r == 0) r = DBUF(o[7], &b[7], 0, m, "val");
    if (r == 0) r = DBUF(o[8], &b[8], 0, m, "s1");
    if (r == 0) r = DBUF(o[9], &b[9], 0, m, "s2");
    if (r == 0) r = IBUF(o[10], &b[10], 0, m, "sg");
    if (r == 0) r = DBUF(o[11], &b[11], 0, (Py_ssize_t) T, "p");
    if (r == 0) r = DBUF(o[12], &b[12], 1, (Py_ssize_t) T, "q");
    if (r == 0) r = DBUF(o[13], &b[13], 1, m, "viol");
    if (r == 0 && m > 46340) { PyErr_SetString(PyExc_ValueError, "interner Fehler: scen_ep_solve"); r = -1; }
    if (r < 0) { rel_n(b, 15); return NULL; }
    ctx_init(&cx);
    st = sl_scen_ep_solve(&cx, T, K, (const double *) b[0].buf, nf, (const double *) b[1].buf, (int) m,
                          (const int32_t *) b[2].buf, (const int32_t *) b[3].buf, (const int32_t *) b[4].buf,
                          (const double *) b[5].buf, (const double *) b[6].buf, (const double *) b[7].buf,
                          (const double *) b[8].buf, (const double *) b[9].buf, (const int32_t *) b[10].buf,
                          (const double *) b[11].buf, regel, (double *) b[12].buf, NULL, (double *) b[13].buf, &vmax,
                          &effn, &code, &conv);
    rel_n(b, 15);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(ddii)", vmax, effn, code, conv);
}

/* slc_scen_wstats(X, T, K, ka, p, q, summ (4 K), R (ka ka)) -> cw */
static PyObject *slc_scen_wstats(PyObject *self, PyObject *args)
{
    PyObject *o[5];
    long long T;
    int K, ka, st, cw = 0;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiiOOOO", &o[0], &T, &K, &ka, &o[1], &o[2], &o[3], &o[4])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (T * K), "X");
    if (r == 0) r = DBUF(o[1], &b[1], 0, (Py_ssize_t) T, "p");
    if (r == 0) r = DBUF(o[2], &b[2], 0, (Py_ssize_t) T, "q");
    if (r == 0) r = DBUF(o[3], &b[3], 1, (Py_ssize_t) 4 * K, "summ");
    if (r == 0) r = DBUF(o[4], &b[4], 1, (Py_ssize_t) ka * ka, "R");
    if (r < 0) { rel_n(b, 5); return NULL; }
    ctx_init(&cx);
    st = sl_scen_wstats(&cx, T, K, ka, (const double *) b[0].buf, (const double *) b[1].buf, (const double *) b[2].buf,
                        (double *) b[3].buf, (double *) b[4].buf, &cw);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(cw);
}

PyMethodDef simlev_ext_slc_dep_methods[] = {
    {"slc_dep_tail", slc_dep_tail, METH_VARARGS, "slc_dep_tail(x, y, u, v, nf, p, regel, out) -> (m, code)  (seit 1.6.7)"},
    {"slc_dep_regime_breaks", slc_dep_regime_breaks, METH_VARARGS, "slc_dep_regime_breaks(cv, k, br) -> nbr  (seit 1.6.7)"},
    {"slc_dep_regime_cor", slc_dep_regime_cor, METH_VARARGS,
     "slc_dep_regime_cor(X, n, d, reg, nlev, pi, pj, rank, out)  (seit 1.6.7)"},
    {"slc_dep_cond_stats", slc_dep_cond_stats, METH_VARARGS,
     "slc_dep_cond_stats(X, n, d, cv, reg, nlev, pi, pj, ppy, tail_q, regel, out, mean_state, warn)  (seit 1.6.7)"},
    {"slc_dep_boot", slc_dep_boot, METH_VARARGS,
     "slc_dep_boot(state, X, n, d, reg, nlev, pi, pj, B, block, cs, regel, ci, dif, nfin)  (seit 1.6.7)"},
    {"slc_dep_basis", slc_dep_basis, METH_VARARGS,
     "slc_dep_basis(X, n, d, day, window, q, regel, C, sd0, tail, ptab) -> (ppy, window)  (seit 1.6.7)"},
    {"slc_dep_pair_stats", slc_dep_pair_stats, METH_VARARGS,
     "slc_dep_pair_stats(L, n, d, agg, q, regel, out, warn) -> (code, wo)  (seit 1.6.7)"},
    {"slc_dep_path_pick", slc_dep_path_pick, METH_VARARGS, "slc_dep_path_pick(npath, max_paths, regel, idx) -> m  (seit 1.6.7)"},
    {"slc_dep_paths_sum", slc_dep_paths_sum, METH_VARARGS, "slc_dep_paths_sum(P, nm, np, h, out)  (seit 1.6.7)"},
    {"slc_dep_dcc", slc_dep_dcc, METH_VARARGS, "slc_dep_dcc(Z, n, k, regel, Qb, Rt, flat, ij) -> (code, a, b, nll)  (seit 1.6.7)"},
    {"slc_scen_crisis", slc_scen_crisis, METH_VARARGS,
     "slc_scen_crisis(P, n, k, day, w, cs, ce, rebalance, ok, se, res)  (seit 1.6.7)"},
    {"slc_scen_cop_fit", slc_scen_cop_fit, METH_VARARGS,
     "slc_scen_cop_fit(X, T, k, fam, nthreads, R, flat) -> (nu, korr, rand, sdk)  (seit 1.6.7)"},
    {"slc_scen_cop_draw", slc_scen_cop_draw, METH_VARARGS,
     "slc_scen_cop_draw(state, n, k, R, nu, st, lo, hi, nthreads, Z) -> (hits, drawn)  (seit 1.6.7)"},
    {"slc_scen_cop_margins", slc_scen_cop_margins, METH_VARARGS,
     "slc_scen_cop_margins(X, T, k, Z, n, art, nu, nthreads, Y, summ, C) -> sd0  (seit 1.6.7)"},
    {"slc_scen_ep_prep", slc_scen_ep_prep, METH_VARARGS,
     "slc_scen_ep_prep(X, T, K, prior, own, ctr, p, m0, sdc, flat)  (seit 1.6.7)"},
    {"slc_scen_ep_solve", slc_scen_ep_solve, METH_VARARGS,
     "slc_scen_ep_solve(X, T, K, F, nf, art, j1, j2, c1, c2, val, s1, s2, sg, p, regel, q, viol) -> (vmax, effn, code, conv)  (seit 1.6.7)"},
    {"slc_scen_wstats", slc_scen_wstats, METH_VARARGS, "slc_scen_wstats(X, T, K, ka, p, q, summ, R) -> cw  (seit 1.6.7)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

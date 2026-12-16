/* python/src/_ext_ind.cpp -- Hüllen des Bereichs IND im Modul simlev._ext (Methodentabelle simlev_ext_ind_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_gfe_research.h nur fuer roll_mean_core, roll_max_core, roll_cov_core, slk_ind_research.h nur fuer die Rechenarten
 * des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif

/* Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist eine Sicht ext::Vec */
#define SIMLEV_IND_VIEW(p, n) (ext::Vec{nullptr, const_cast<double*>(p), (Py_ssize_t) (n)})
#define SIMLEV_IND_PTR(r) ((r).ptr)
#include "core/slk_ind_core.h"
#include "core/slk_ind_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

namespace {

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich wie int */
bool int_ok(Py_ssize_t v, const char* fn, const char* arg) {
    if (v >= -2147483647 - 1 && v <= 2147483647) return true;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [-2147483648, 2147483647]", fn, arg, v);
    return false;
}

PyObject* r_ind_run(PyObject*, PyObject* args) {
    PyObject *oX, *otr, *od, *opar, *oout, *oinfo;
    int fam, method, k, nout;
    const char* fn = "ind_run";
    if (!PyArg_ParseTuple(args, "iiOiOOOiOO:ind_run", &fam, &method, &oX, &k, &otr, &od, &opar, &nout, &oout, &oinfo))
        return nullptr;
    ext::Buf X, tr, d, par, out, info;
    if (!ext::get(oX, X, 'd', false, fn, "X")) return nullptr;
    if (k < 1 || X.n % k != 0 || nout < 1) {
        PyErr_SetString(PyExc_ValueError, "ind_run: Abmessungen passen nicht");
        return nullptr;
    }
    const Py_ssize_t m = X.n / k;
    if (otr != Py_None && !ext::get(otr, tr, 'i', false, fn, "trading", X.n)) return nullptr;
    if (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", m)) return nullptr;
    if (!ext::get(opar, par, 'd', false, fn, "par") || !ext::get(oout, out, 'd', true, fn, "out", m * nout) ||
        !ext::get(oinfo, info, 'd', true, fn, "info", 4) || !int_ok(par.n, "indicator", "n_par")) return nullptr;
    if (!ext::run([&] {
            simlev::ind::Call c;
            c.fam = fam; c.method = method;
            c.n_X = X.n; c.X = X.d(); c.m = m; c.k = k;
            c.n_trading = otr == Py_None ? 0 : tr.n;
            c.trading = otr == Py_None ? nullptr : reinterpret_cast<const int32_t*>(tr.i());
            c.n_day = od == Py_None ? 0 : d.n;
            c.day = od == Py_None ? nullptr : d.d();
            c.par = par.d(); c.n_par = (int) par.n;
            c.cap_out = out.n; c.out = out.d(); c.n_out = nout;
            c.cap_info = info.n; c.info = info.d();
            simlev::ind::run(c);
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_sig_cond(PyObject*, PyObject* args) {
    PyObject *ox, *oh, *ob, *os;
    int n;
    double ppy, thr, band, tol;
    long long lag;
    const char* fn = "sig_cond";
    if (!PyArg_ParseTuple(args, "OOidddLdOO:sig_cond", &ox, &oh, &n, &ppy, &thr, &band, &lag, &tol, &ob, &os))
        return nullptr;
    ext::Buf x, h, b, s;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if ((oh != Py_None && !ext::get(oh, h, 'i', false, fn, "handel", x.n)) ||
        !ext::get(ob, b, 'i', true, fn, "buy", x.n) || !ext::get(os, s, 'i', true, fn, "sell", x.n)) return nullptr;
    int64_t nf = 0;
    if (!ext::run([&] {
            simlev::ind::sig_volatility(x.d(), x.n, oh == Py_None ? 0 : h.n,
                                        oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()), n, ppy, thr,
                                        band, (int64_t) lag, tol, reinterpret_cast<int32_t*>(b.i()),
                                        reinterpret_cast<int32_t*>(s.i()), &nf);
        })) return nullptr;
    return PyLong_FromLongLong((long long) nf);
}

PyObject* r_ind_rotvol(PyObject*, PyObject* args) {
    PyObject *ox, *oh, *ov, *on;
    int n;
    const char* fn = "ind_rotvol";
    if (!PyArg_ParseTuple(args, "OOiOO:ind_rotvol", &ox, &oh, &n, &ov, &on)) return nullptr;
    ext::Buf x, h, v, ng;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if ((oh != Py_None && !ext::get(oh, h, 'i', false, fn, "handel", x.n)) ||
        !ext::get(ov, v, 'd', true, fn, "vol", x.n) || !ext::get(on, ng, 'd', true, fn, "neg", 1)) return nullptr;
    if (!ext::run([&] {
            int64_t k = 0;
            simlev::ind::rot_vol(x.d(), x.n, oh == Py_None ? 0 : h.n,
                                 oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()), n, v.d(), &k);
            ng.d()[0] = (double) k;
        })) return nullptr;
    Py_RETURN_NONE;
}


// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_ind_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _pz_ind.py, _ipr_pruefen.py, _reg_regimes.py, _ind_dependence.py, _ind_analysis_tests.py und _ind_signals.py)
// ---------------------------------------------------------------------------

// ind_sa_lrv(x, n, L, out): Langfristige Varianz (op 11, .sa_lrv): x = (a, b) je n Werte, L (Lag, ohne Pruefung) -> out
// 1
PyObject* py_ind_sa_lrv(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, L;
    if (!PyArg_ParseTuple(args, "OddO:ind_sa_lrv", &ox, &n, &L, &oout)) return nullptr;
    const double par[2] = {n, L};
    return ext::rv_call("ind_sa_lrv", 11, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_11(nx, x, 2, par, nout, out, nullptr);
    });
}

// ind_hac_cov(x, T, k, lag, out): Newey-West-Kovarianz (op 12, .hac_cov): x = Y (T x k), lag (NaN = Standard) -> out k
// k + 1 (zuletzt 1 = trunc(lag) >= T)
PyObject* py_ind_hac_cov(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, k, lag;
    if (!PyArg_ParseTuple(args, "OdddO:ind_hac_cov", &ox, &T, &k, &lag, &oout)) return nullptr;
    const double par[3] = {T, k, lag};
    return ext::rv_call("ind_hac_cov", 12, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_12(nx, x, 3, par, nout, out, nullptr);
    });
}

// ind_flach(x, n, d, kurse, out): Spalten ohne Schwankung (op 66): x = X (n x d), kurse 0 Werte (Renditen) / 1 Kurse ->
// out d (1 = ohne Schwankung)
PyObject* py_ind_flach(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, d, kurse;
    if (!PyArg_ParseTuple(args, "OdddO:ind_flach", &ox, &n, &d, &kurse, &oout)) return nullptr;
    const double par[3] = {n, d, kurse};
    return ext::rv_call("ind_flach", 66, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_66(nx, x, 3, par, nout, out, nullptr);
    });
}

// ind_cut_seq(T, k, out): Klassen von cut(seq_len(T), k) (op 58 Art 11): T, k -> out T + 1 (zuletzt 1 = cut scheitert)
PyObject* py_ind_cut_seq(PyObject*, PyObject* args) {
    PyObject* oout;
    double T, k;
    if (!PyArg_ParseTuple(args, "ddO:ind_cut_seq", &T, &k, &oout)) return nullptr;
    const double par[3] = {11, T, k};
    return ext::rv_call("ind_cut_seq", 58, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_dep_11(0, nullptr, 3, par, nout, out);
    });
}

// ind_rminmax(x, is_max, out): min(x) bzw. max(x) wie R (op 58 Art 13): is_max 0 min / 1 max -> out 1
PyObject* py_ind_rminmax(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double is_max;
    if (!PyArg_ParseTuple(args, "OdO:ind_rminmax", &ox, &is_max, &oout)) return nullptr;
    const double par[2] = {13, is_max};
    return ext::rv_call("ind_rminmax", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_13(nx, x, 2, par, nout, out);
    });
}

// ind_cutb(x, n, k, nb, out): Bereiche wie cutb() von signal_analysis (op 60 Art 1): x = (Signal (n), Grenzen (nb)), k
// Klassen -> out 3 + 2 n + nb
PyObject* py_ind_cutb(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, k, nb;
    if (!PyArg_ParseTuple(args, "OdddO:ind_cutb", &ox, &n, &k, &nb, &oout)) return nullptr;
    const double par[4] = {1, n, k, nb};
    return ext::rv_call("ind_cutb", 60, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_optat_1(nx, x, 4, par, nout, out);
    });
}

// ind_sig_ema(x, n, wie_ema, out): EMA der Signale (op 62 Art 0): x = v, n, wie_ema 0 .sig_ema / 1 .ema -> out nx
PyObject* py_ind_sig_ema(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, wie_ema;
    if (!PyArg_ParseTuple(args, "OddO:ind_sig_ema", &ox, &n, &wie_ema, &oout)) return nullptr;
    const double par[3] = {0, n, wie_ema};
    return ext::rv_call("ind_sig_ema", 62, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_tsp_0(nx, x, 3, par, nout, out);
    });
}

}  // namespace

#undef SIMLEV_IND_VIEW
#undef SIMLEV_IND_PTR

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_ind_ana.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

/* slc_ana_forward(px, horizon, step, t0 int32 | None, fwd | None) -> (m, n_inf); ohne t0 nur zaehlen */
static PyObject *slc_ana_forward(PyObject *self, PyObject *args)
{
    PyObject *p, *t, *f;
    long long h, s;
    Py_buffer vp = {}, vt = {}, vf = {};
    int64_t m = 0, ni = 0;
    int st;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOO", &p, &h, &s, &t, &f)) return NULL;
    if (DBUF(p, &vp, 0, -1, "px") < 0) return NULL;
    const int voll = t != Py_None;
    if (voll) {
        if (IBUF(t, &vt, 1, -1, "t0") < 0) { rel(&vp); return NULL; }
        if (DBUF(f, &vf, 1, vt.len / 4, "fwd") < 0) { rel(&vp); rel(&vt); return NULL; }
    }
    ctx_init(&cx);
    st = sl_ana_forward(&cx, vp.len / 8, (const double *) vp.buf, h, s, &m, voll ? vt.len / 4 : 0,
                        voll ? (int32_t *) vt.buf : NULL, voll ? vf.len / 8 : 0, voll ? (double *) vf.buf : NULL, &ni);
    if (st == SL_OK && voll && m != vt.len / 4) st = sl_fail(&cx, SL_EARG, "interner Fehler: ana_forward t0");
    rel(&vp); rel(&vt); rel(&vf);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LL)", (long long) m, (long long) ni);
}

/* slc_ana_bins(sig, fwd, code int32, nlev, horizon, step, day, px, t0 int32, ppy, regel, tab (10 x nlev), used uint8,
 * overall (6), spread (3), n_nan int64 (4)) -> verfahren; px (Länge von day) und t0 (Länge von sig) seit 1.7.1 */
static PyObject *slc_ana_bins(PyObject *self, PyObject *args)
{
    PyObject *o[4], *d, *pxo, *t0o, *out[5];
    int nlev, regel, st, k, verf = 0;
    long long h, s;
    double ppy;
    Py_buffer vi[4] = {}, vd = {}, vp = {}, vt = {}, vo[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOiLLOOOdiOOOOO", &o[0], &o[1], &o[2], &nlev, &h, &s, &d, &pxo, &t0o, &ppy, &regel,
                          &out[0], &out[1], &out[2], &out[3], &out[4])) return NULL;
    if (DBUF(o[0], &vi[0], 0, -1, "sig") < 0) return NULL;
    const Py_ssize_t n = vi[0].len / 8;
    int r = DBUF(o[1], &vi[1], 0, n, "fwd");
    if (r == 0) r = IBUF(o[2], &vi[2], 0, n, "code");
    if (r == 0) r = DBUF(d, &vd, 0, -1, "day");
    if (r == 0) r = DBUF(pxo, &vp, 0, vd.len / 8, "px");
    if (r == 0) r = IBUF(t0o, &vt, 0, n, "t0");
    if (r == 0) r = DBUF(out[0], &vo[0], 1, (Py_ssize_t) 10 * nlev, "tab");
    if (r == 0) r = BBUF(out[1], &vo[1], 1, nlev, "used");
    if (r == 0) r = DBUF(out[2], &vo[2], 1, 6, "overall");
    if (r == 0) r = DBUF(out[3], &vo[3], 1, 3, "spread");
    if (r == 0) r = LBUF(out[4], &vo[4], 1, 4, "n_nan");
    if (r < 0) { for (k = 0; k < 3; k++) rel(&vi[k]); rel(&vd); rel(&vp); rel(&vt); for (k = 0; k < 5; k++) rel(&vo[k]); return NULL; }
    ctx_init(&cx);
    st = sl_ana_bins(&cx, n, (const double *) vi[0].buf, vi[1].len / 8, (const double *) vi[1].buf, vi[2].len / 4,
                     (const int32_t *) vi[2].buf, nlev, h, s, vd.len / 8, (const double *) vd.buf, vp.len / 8,
                     (const double *) vp.buf, vt.len / 4, (const int32_t *) vt.buf, ppy, regel, vo[0].len / 8,
                     (double *) vo[0].buf, (unsigned char *) vo[1].buf, vo[2].len / 8, (double *) vo[2].buf,
                     vo[3].len / 8, (double *) vo[3].buf, &verf, vo[4].len / 8, (int64_t *) vo[4].buf);
    for (k = 0; k < 3; k++) rel(&vi[k]);
    rel(&vd); rel(&vp); rel(&vt);
    for (k = 0; k < 5; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(verf);
}

/* slc_ana_group_mean(x, g1 int32, n1, g2 int32, n2, mean (n2 x n1), cnt int64 (n2 x n1)) */
static PyObject *slc_ana_group_mean(PyObject *self, PyObject *args)
{
    PyObject *x, *a, *b, *m, *c;
    int n1, n2, st, r;
    Py_buffer vx = {}, va = {}, vb = {}, vm = {}, vc = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOiOO", &x, &a, &n1, &b, &n2, &m, &c)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    r = IBUF(a, &va, 0, n, "g1");
    if (r == 0) r = IBUF(b, &vb, 0, n, "g2");
    if (r == 0) r = DBUF(m, &vm, 1, (Py_ssize_t) n1 * n2, "mean");
    if (r == 0) r = LBUF(c, &vc, 1, (Py_ssize_t) n1 * n2, "cnt");
    if (r < 0) { rel(&vx); rel(&va); rel(&vb); rel(&vm); rel(&vc); return NULL; }
    ctx_init(&cx);
    st = sl_ana_group_mean(&cx, n, (const double *) vx.buf, va.len / 4, (const int32_t *) va.buf, n1, vb.len / 4,
                           (const int32_t *) vb.buf, n2, vm.len / 8, (double *) vm.buf, vc.len / 8, (int64_t *) vc.buf);
    rel(&vx); rel(&va); rel(&vb); rel(&vm); rel(&vc);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ana_polyfit(x, y, degree, coef (degree + 1), fitted (n), basis (2)) -> (r2, rank, grad) */
static PyObject *slc_ana_polyfit(PyObject *self, PyObject *args)
{
    PyObject *x, *y, *c, *f, *b;
    int degree, st, r, rk = 0, gr = 0;
    double r2 = 0;
    Py_buffer vx = {}, vy = {}, vc = {}, vf = {}, vb = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOOO", &x, &y, &degree, &c, &f, &b)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    const Py_ssize_t n = vx.len / 8;
    r = DBUF(y, &vy, 0, n, "y");
    if (r == 0) r = DBUF(c, &vc, 1, (Py_ssize_t) degree + 1, "coef");
    if (r == 0) r = DBUF(f, &vf, 1, n, "fitted");
    if (r == 0) r = DBUF(b, &vb, 1, 2, "basis");
    if (r < 0) { rel(&vx); rel(&vy); rel(&vc); rel(&vf); rel(&vb); return NULL; }
    ctx_init(&cx);
    st = sl_ana_polyfit(&cx, n, (const double *) vx.buf, vy.len / 8, (const double *) vy.buf, degree, vc.len / 8,
                        (double *) vc.buf, (double *) vf.buf, vb.len / 8, (double *) vb.buf, &r2, &rk, &gr);
    rel(&vx); rel(&vy); rel(&vc); rel(&vf); rel(&vb);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(dii)", r2, rk, gr);
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef LBUF

#define PY_SSIZE_T_CLEAN

#include "core/slc_ind_prep.h"

extern "C" {

static inline int buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                      const char *what, int opt)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, opt); }

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_mom_score(d float64 (n), lb int32, X float64 (na, n), type, S float64 (na, n)[, unit, w float64 (nlb), M int32
 * (na, n)]); seit 1.6.6: type 2 = Gewichte w, unit 1 = Rückblicke in Handelstagen mit den Handelstagen M
 * */
static PyObject *slc_mom_score(PyObject *self, PyObject *args)
{
    PyObject *d, *lb, *X, *S, *w = Py_None, *M = Py_None;
    int type, st, unit = 0;
    Py_buffer bd, bl, bx, bS, bw, bm;
    sl_ctx cx;
    int64_t n, na, *back;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOiO|iOO", &d, &lb, &X, &type, &S, &unit, &w, &M)) return NULL;
    if (buf(d, &bd, 0, 8, "d", "d (float64)", 0) < 0) return NULL;
    if (buf(lb, &bl, 0, 4, "il", "lb (int32)", 0) < 0) { rel(&bd); return NULL; }
    if (buf(X, &bx, 0, 8, "d", "X (float64)", 0) < 0) { rel(&bd); rel(&bl); return NULL; }
    if (buf(S, &bS, 1, 8, "d", "S (float64)", 0) < 0) { rel(&bd); rel(&bl); rel(&bx); return NULL; }
    n = N(bd); na = n > 0 ? N(bx) / n : 0;
    if (na * n != N(bx) || N(bS) != N(bx) || !int_ok(N(bl), "sl_mom_score", "nlb")) {
        rel(&bd); rel(&bl); rel(&bx); rel(&bS);
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_TypeError, "interner Fehler: mom_score Laengen");
        return NULL;
    }
    if (type == 2) {
        if (w == Py_None || buf(w, &bw, 0, 8, "d", "w (float64)", 0) < 0) {
            rel(&bd); rel(&bl); rel(&bx); rel(&bS);
            if (!PyErr_Occurred()) PyErr_SetString(PyExc_TypeError, "interner Fehler: mom_score Gewichte");
            return NULL;
        }
        if (N(bw) != N(bl)) {
            rel(&bd); rel(&bl); rel(&bx); rel(&bS); rel(&bw);
            PyErr_SetString(PyExc_TypeError, "interner Fehler: mom_score Gewichte");
            return NULL;
        }
    }
    ctx_init(&cx);
    if (unit == 1) {
        if (M == Py_None || buf(M, &bm, 0, 4, "il", "M (int32)", 0) < 0) {
            rel(&bd); rel(&bl); rel(&bx); rel(&bS); if (type == 2) rel(&bw);
            if (!PyErr_Occurred()) PyErr_SetString(PyExc_TypeError, "interner Fehler: mom_score Handelstage");
            return NULL;
        }
        if (N(bm) != N(bx)) {
            rel(&bd); rel(&bl); rel(&bx); rel(&bS); rel(&bm); if (type == 2) rel(&bw);
            PyErr_SetString(PyExc_TypeError, "interner Fehler: mom_score Handelstage");
            return NULL;
        }
        st = sl_mom_score_td(&cx, n, na, N(bx), (const double *) bx.buf, N(bm), (const int *) bm.buf, (int) N(bl),
                             (const int *) bl.buf, type, type == 2 ? N(bw) : 0,
                             type == 2 ? (const double *) bw.buf : NULL, N(bS), (double *) bS.buf);
        rel(&bm);
    } else {
        const int64_t nback = n * N(bl);   /* Rückblicke n x nlb (Teil des Puffers) */
        back = (int64_t *) PyMem_Malloc(sizeof(int64_t) * (size_t) ((n > 0 ? n : 1) * (N(bl) > 0 ? N(bl) : 1)));
        if (!back) { rel(&bd); rel(&bl); rel(&bx); rel(&bS); if (type == 2) rel(&bw); return PyErr_NoMemory(); }
        st = sl_mom_back(&cx, n, (const double *) bd.buf, (int) N(bl), (const int *) bl.buf, nback, back);
        if (st == SL_OK && type == 2)
            st = sl_mom_score_w(&cx, n, na, N(bx), (const double *) bx.buf, (int) N(bl), nback, back, N(bw),
                                (const double *) bw.buf, N(bS), (double *) bS.buf);
        else if (st == SL_OK)
            st = sl_mom_score(&cx, n, na, N(bx), (const double *) bx.buf, (int) N(bl), nback, back, type, N(bS),
                              (double *) bS.buf);
        PyMem_Free(back);
    }
    if (type == 2) rel(&bw);
    rel(&bd); rel(&bl); rel(&bx); rel(&bS);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

}  /* extern "C" */

#undef N

#define PY_SSIZE_T_CLEAN

#include <stdlib.h>

extern "C" {

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static inline int fbuf(PyObject *o, Py_buffer *v, int opt, const char *what)
{ return hull_buf(o, v, 0, 8, "d", -1, what, opt); }
static inline int bbuf(PyObject *o, Py_buffer *v, int w, int opt, const char *what)
{ return hull_buf(o, v, w, 1, "?", -1, what, opt); }

static PyObject *fehler(const char *what)
{
    PyErr_Format(PyExc_TypeError, "interner Fehler: %s", what);
    return NULL;
}

/* bool-Feld -> int (0/1) in neuem Speicher; *m = Zahl der wahren Werte */
static int *ints(const Py_buffer *v, int64_t *m)
{
    int64_t i, n = N(*v);
    int *r = (int *) malloc(sizeof(int) * (size_t) (n + 1));
    if (!r) return NULL;
    *m = 0;
    for (i = 0; i < n; i++) { r[i] = ((const unsigned char *) v->buf)[i] != 0; *m += r[i]; }
    return r;
}

static void aus_bool(const int *s, Py_buffer *v)
{
    int64_t i, n = N(*v);
    for (i = 0; i < n; i++) ((unsigned char *) v->buf)[i] = (unsigned char) (s[i] != 0);
}

/* Abschluss mit Maske (bool, n oder None) und den Bedingungen bc/sc (int, m) in buy/sell (bool, n) */
static PyObject *abschluss(sl_ctx *cx, int st, Py_buffer *bh, int64_t m, int64_t n_bc, int *bc, int64_t n_sc, int *sc,
                           long long lag, double tol, Py_buffer *bb, Py_buffer *bs)
{
    int64_t n = N(*bb), mh = m;
    int *h = NULL, *ob = NULL;
    if (st == SL_OK && bh->obj) {
        h = ints(bh, &mh);
        if (!h) { PyErr_NoMemory(); return NULL; }
        if (N(*bh) != n) { free(h); return fehler("sig: Maske hat die falsche Laenge"); }
    }
    if (st == SL_OK) {
        ob = (int *) malloc(sizeof(int) * (size_t) (2 * n + 1));
        if (!ob) { free(h); PyErr_NoMemory(); return NULL; }
        st = sl_sig_run(cx, n, h, m, n_bc, bc, n_sc, sc, (int64_t) lag, tol, ob, ob + n);
        if (st == SL_OK) { aus_bool(ob, bb); aus_bool(ob + n, bs); }
    }
    free(h); free(ob);
    if (finish(cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_run(handel bool|None, bc bool (m), sc bool (m), lag, tol, buy bool (n), sell bool (n)) */
static PyObject *slc_sig_run(PyObject *self, PyObject *args)
{
    PyObject *handel, *bc, *sc, *buy, *sell, *r;
    long long lag;
    double tol;
    Py_buffer bh, b1, b2, bb, bs;
    int64_t m, k;
    int *c1, *c2;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOLdOO", &handel, &bc, &sc, &lag, &tol, &buy, &sell)) return NULL;
    if (bbuf(handel, &bh, 0, 1, "handel (bool)") < 0) return NULL;
    if (bbuf(bc, &b1, 0, 0, "bc (bool)") < 0) { rel(&bh); return NULL; }
    if (bbuf(sc, &b2, 0, 0, "sc (bool)") < 0) { rel(&bh); rel(&b1); return NULL; }
    if (bbuf(buy, &bb, 1, 0, "buy (bool)") < 0) { rel(&bh); rel(&b1); rel(&b2); return NULL; }
    if (bbuf(sell, &bs, 1, 0, "sell (bool)") < 0) { rel(&bh); rel(&b1); rel(&b2); rel(&bb); return NULL; }
    m = N(b1);
    if (N(b2) != m || N(bs) != N(bb)) r = fehler("sig_run: Laengen");
    else {
        c1 = ints(&b1, &k); c2 = ints(&b2, &k);
        if (!c1 || !c2) { free(c1); free(c2); r = PyErr_NoMemory(); }
        else {
            ctx_init(&cx);
            r = abschluss(&cx, SL_OK, &bh, m, N(b1), c1, N(b2), c2, lag, tol, &bb, &bs);
            free(c1); free(c2);
        }
    }
    rel(&bh); rel(&b1); rel(&b2); rel(&bb); rel(&bs);
    return r;
}

/* slc_sig_signal(art, handel bool|None, x float64 (m), y float64 (m)|None, par float64, lag, tol, buy int32 (n),
 * sell int32 (n)); Ergebnis 0/1 */
static PyObject *slc_sig_signal(PyObject *self, PyObject *args)
{
    PyObject *handel, *x, *y, *par, *buy, *sell;
    int art, st;
    long long lag;
    double tol;
    Py_buffer bh, bx, by, bp, bb, bs;
    int64_t n, m, mh = 0;
    int *h = NULL;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOOOLdOO", &art, &handel, &x, &y, &par, &lag, &tol, &buy, &sell)) return NULL;
    if (bbuf(handel, &bh, 0, 1, "handel (bool)") < 0) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) { rel(&bh); return NULL; }
    if (fbuf(y, &by, 1, "y (float64)") < 0) { rel(&bh); rel(&bx); return NULL; }
    if (fbuf(par, &bp, 0, "par (float64)") < 0) { rel(&bh); rel(&bx); rel(&by); return NULL; }
    if (hull_buf(buy, &bb, 1, 4, "il", -1, "buy (int32)", 0) < 0) { rel(&bh); rel(&bx); rel(&by); rel(&bp); return NULL; }
    if (hull_buf(sell, &bs, 1, 4, "il", -1, "sell (int32)", 0) < 0) {
        rel(&bh); rel(&bx); rel(&by); rel(&bp); rel(&bb); return NULL;
    }
    n = N(bb); m = N(bx);
    st = -1;
    if (N(bs) != n || (by.obj && N(by) != m) || (bh.obj && N(bh) != n) || (!bh.obj && n != m)) fehler("sig_signal: Laengen");
    else if (!int_ok(N(bp), "sl_sig_signal", "npar")) { /* Meldung gesetzt */ }
    else if (bh.obj && !(h = ints(&bh, &mh))) PyErr_NoMemory();
    else {
        ctx_init(&cx);
        st = sl_sig_signal(&cx, art, n, h, m, N(bx), (const double *) bx.buf, by.obj ? N(by) : 0,
                           by.obj ? (const double *) by.buf : NULL, (int) N(bp), (const double *) bp.buf, (int64_t) lag,
                           tol, (int *) bb.buf, (int *) bs.buf);
    }
    free(h);
    rel(&bh); rel(&bx); rel(&by); rel(&bp); rel(&bb); rel(&bs);
    if (st == -1) return NULL;
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_state(buy float64 (n), sell float64 (n), initial, out bool (n)) */
static PyObject *slc_sig_state(PyObject *self, PyObject *args)
{
    PyObject *buy, *sell, *out;
    int initial, st = -1;
    Py_buffer b1, b2, bo;
    int *o = NULL;
    int64_t n;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpO", &buy, &sell, &initial, &out)) return NULL;
    if (fbuf(buy, &b1, 0, "buy (float64)") < 0) return NULL;
    if (fbuf(sell, &b2, 0, "sell (float64)") < 0) { rel(&b1); return NULL; }
    if (bbuf(out, &bo, 1, 0, "out (bool)") < 0) { rel(&b1); rel(&b2); return NULL; }
    n = N(b1);
    if (N(b2) != n || N(bo) != n) fehler("sig_state: Laengen");
    else if (!(o = (int *) malloc(sizeof(int) * (size_t) (n + 1)))) PyErr_NoMemory();
    else {
        ctx_init(&cx);
        st = sl_sig_state(&cx, n, (const double *) b1.buf, N(b2), (const double *) b2.buf, initial, o);
        if (st == SL_OK) aus_bool(o, &bo);
    }
    free(o);
    rel(&b1); rel(&b2); rel(&bo);
    if (st == -1) return NULL;
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_sig_combine(V float64 (k, n), alle, out int32 (n)) -> True, wenn ein Wert von V fehlt */
static PyObject *slc_sig_combine(PyObject *self, PyObject *args)
{
    PyObject *V, *out;
    int alle, st, mit_na = 0, quelle = 0;
    Py_ssize_t k;
    Py_buffer bv, bo;
    int64_t n;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnpO", &V, &k, &alle, &out)) return NULL;
    if (fbuf(V, &bv, 0, "V (float64)") < 0) return NULL;
    if (hull_buf(out, &bo, 1, 4, "il", -1, "out (int32)", 0) < 0) { rel(&bv); return NULL; }
    n = N(bo);
    if (k < 1 || k > 1000000 || N(bv) != n * (int64_t) k) { rel(&bv); rel(&bo); return fehler("sig_combine: Laengen"); }
    ctx_init(&cx);
    st = sl_sig_combine(&cx, n, (int) k, N(bv), (const double *) bv.buf, alle, 0, NULL, 0, (int *) bo.buf, &mit_na,
                        &quelle);
    rel(&bv); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(mit_na);
}

}

#undef N

extern "C" {

PyMethodDef simlev_ext_ind_methods[] = {
    {"ind_run", r_ind_run, METH_VARARGS,
     "ind_run(fam, method, X, k, trading, day, par, n_out, out, info): Methode der Indikatorbibliothek"},
    {"sig_cond", r_sig_cond, METH_VARARGS,
     "sig_cond(x, handel, n, ppy, threshold, band, lag, tol, buy, sell): Signale von signal_volatility"},
    {"ind_rotvol", r_ind_rotvol, METH_VARARGS,
     "ind_rotvol(x, handel, n, vol, neg): Schwankung einer Anlage fuer die Rotation"},
    {"slc_ana_forward", slc_ana_forward, METH_VARARGS, "slc_ana_forward(px, horizon, step, t0, fwd) -> (m, n_inf)"},
    {"slc_ana_bins", slc_ana_bins, METH_VARARGS, "slc_ana_bins(sig, fwd, code, nlev, horizon, step, day, ppy, regel, tab, used, overall, spread, n_nan) -> verfahren"},
    {"slc_ana_group_mean", slc_ana_group_mean, METH_VARARGS, "slc_ana_group_mean(x, g1, n1, g2, n2, mean, cnt)"},
    {"slc_ana_polyfit", slc_ana_polyfit, METH_VARARGS, "slc_ana_polyfit(x, y, degree, coef, fitted, basis) -> (r2, rank)"},
    {"slc_mom_score", slc_mom_score, METH_VARARGS, "slc_mom_score(d, lb, X, type, S): Momentum-Scores"},
    {"slc_sig_run", slc_sig_run, METH_VARARGS, "slc_sig_run(handel, bc, sc, lag, tol, buy, sell)"},
    {"slc_sig_signal", slc_sig_signal, METH_VARARGS, "slc_sig_signal(art, handel, x, y, par, lag, tol, buy, sell)"},
    {"slc_sig_state", slc_sig_state, METH_VARARGS, "slc_sig_state(buy, sell, initial, out)"},
    {"slc_sig_combine", slc_sig_combine, METH_VARARGS, "slc_sig_combine(V, k, alle, out) -> mit_na"},
    {"ind_sa_lrv", py_ind_sa_lrv, METH_VARARGS, "ind_sa_lrv(x, n, L, out): op 11"},
    {"ind_hac_cov", py_ind_hac_cov, METH_VARARGS, "ind_hac_cov(x, T, k, lag, out): op 12"},
    {"ind_flach", py_ind_flach, METH_VARARGS, "ind_flach(x, n, d, kurse, out): op 66"},
    {"ind_cut_seq", py_ind_cut_seq, METH_VARARGS, "ind_cut_seq(T, k, out): op 58 Art 11"},
    {"ind_rminmax", py_ind_rminmax, METH_VARARGS, "ind_rminmax(x, is_max, out): op 58 Art 13"},
    {"ind_cutb", py_ind_cutb, METH_VARARGS, "ind_cutb(x, n, k, nb, out): op 60 Art 1"},
    {"ind_sig_ema", py_ind_sig_ema, METH_VARARGS, "ind_sig_ema(x, n, wie_ema, out): op 62 Art 0"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

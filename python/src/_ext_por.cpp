/* python/src/_ext_por.cpp -- Hüllen des Bereichs POR im Modul simlev._ext (Methodentabelle simlev_ext_por_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne und die Bausteine des
 * Verteilers research_vec (slk_iba_verteiler.h, nur in _ext_iba.cpp) bleiben ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

namespace {

bool need_len(const ext::Buf& b, Py_ssize_t len, const char* fn, const char* name) {
    if (b.n < len) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' ist zu kurz (%zd statt mindestens %zd).", fn, name, b.n, len);
        return false;
    }
    return true;
}

/* Klasse-2-Größe aus einer 64-Bit-Quelle als int: Bereich wie int */
bool int_ok(Py_ssize_t v, const char* fn, const char* arg) {
    if (v >= -2147483647 - 1 && v <= 2147483647) return true;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [-2147483648, 2147483647]", fn, arg, v);
    return false;
}

bool mat_dims(const ext::Buf& b, Py_ssize_t nr, int nc, const char* fn, const char* name) {
    if (nr < 0 || nc < 0 || nr * nc != b.n) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' passt nicht zu %zd x %d.", fn, name, nr, nc);
        return false;
    }
    return true;
}

PyObject* r_proj(PyObject*, PyObject* args) {
    PyObject *ov, *olo, *ohi, *oout;
    const char* fn = "proj_box_simplex";
    if (!PyArg_ParseTuple(args, "OOOO:proj_box_simplex", &ov, &olo, &ohi, &oout)) return nullptr;
    ext::Buf v, lo, hi, out;
    if (!ext::get(ov, v, 'd', false, fn, "v")) return nullptr;
    const Py_ssize_t n = v.n;
    if (!ext::get(olo, lo, 'd', false, fn, "lo", n) || !ext::get(ohi, hi, 'd', false, fn, "hi", n) ||
        !ext::get(oout, out, 'd', true, fn, "out", n) || !int_ok(n, fn, "n")) return nullptr;
    if (!ext::run([&] {
            simlev::proj_box_simplex(v.d(), (int64_t) lo.n, lo.d(), (int64_t) hi.n, hi.d(), (int) n, out.d());
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_qp(PyObject*, PyObject* args) {
    PyObject *oQ, *oc, *olo, *ohi, *ow0, *oout;
    int nr, nc, maxit;
    double L, tol;
    const char* fn = "qp_box_simplex";
    if (!PyArg_ParseTuple(args, "OiiOOOOdidO:qp_box_simplex", &oQ, &nr, &nc, &oc, &olo, &ohi, &ow0, &L,
                          &maxit, &tol, &oout)) return nullptr;
    ext::Buf Q, c, lo, hi, w0, out;
    if (!ext::get(oQ, Q, 'd', false, fn, "Q") || !mat_dims(Q, nr, nc, fn, "Q") ||
        !ext::get(oc, c, 'd', false, fn, "cvec") || !ext::get(olo, lo, 'd', false, fn, "lo") ||
        !ext::get(ohi, hi, 'd', false, fn, "hi") || !ext::get(ow0, w0, 'd', false, fn, "w0") ||
        !ext::get(oout, out, 'd', true, fn, "out", nc)) return nullptr;
    if (nr < nc) {
        PyErr_Format(PyExc_ValueError, "%s: 'Q' braucht mindestens so viele Zeilen wie Spalten.", fn);
        return nullptr;
    }
    if (!need_len(c, nc, fn, "cvec") || !need_len(lo, nc, fn, "lo") || !need_len(hi, nc, fn, "hi") ||
        !need_len(w0, nc, fn, "w0")) return nullptr;
    if (!ext::run([&] {
            ext::Vec w = simlev::qp_box_simplex(ext::mat(Q, nr, nc), ext::vec(c), ext::vec(lo), ext::vec(hi),
                                                ext::vec(w0), L, maxit, tol);
            ext::put(out, w.ptr, w.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

// opt_weights(R, T, N, S, mu, lo, hi, budget, par, w, warn) -> (code, info, msg) (seit 1.7.0): R T x N und S N x N
// spaltenweise, mu und budget N oder None, par 7 = (ppy, method, risk_free, risk_aversion, alpha, coarse, regel), w N,
// warn 8 (Zaehler; slk_por_research.h opt_weights)
PyObject* r_opt_weights(PyObject*, PyObject* args) {
    PyObject *oR, *oS, *omu, *olo, *ohi, *obu, *opar, *ow, *owarn;
    Py_ssize_t T;
    int N;
    const char* fn = "opt_weights";
    if (!PyArg_ParseTuple(args, "OniOOOOOOOO:opt_weights", &oR, &T, &N, &oS, &omu, &olo, &ohi, &obu, &opar, &ow, &owarn))
        return nullptr;
    ext::Buf R, S, mu, lo, hi, bu, par, w, warn;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") || !ext::get(oS, S, 'd', false, fn, "S") ||
        !mat_dims(S, N, N, fn, "S") || !ext::get(olo, lo, 'd', false, fn, "lo", N) ||
        !ext::get(ohi, hi, 'd', false, fn, "hi", N) || !ext::get(opar, par, 'd', false, fn, "par", 7) ||
        !ext::get(ow, w, 'd', true, fn, "w", N) || !ext::get(owarn, warn, 'd', true, fn, "warn", 8)) return nullptr;
    if (omu != Py_None && !ext::get(omu, mu, 'd', false, fn, "mu", N)) return nullptr;
    if (obu != Py_None && !ext::get(obu, bu, 'd', false, fn, "budget", N)) return nullptr;
    const double* q = par.d();
    bool ok = true;
    int code = 0, info = 0;
    int64_t nw[8];
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            const int method = simlev::por_par_int_(fn, "par[1]", q[1], 1, 10);
            const int coarse = simlev::por_par_int_(fn, "par[5]", q[5], 0, 1);
            const int regel = simlev::por_par_int_(fn, "par[6]", q[6], 0, 1);
            ok = simlev::opt_weights(T, N, (int64_t) R.n, R.d(), (int64_t) S.n, S.d(), q[0],
                                     omu != Py_None ? (int64_t) mu.n : 0, omu != Py_None ? mu.d() : nullptr, method,
                                     (int64_t) lo.n, lo.d(), (int64_t) hi.n, hi.d(), q[2], q[3],
                                     obu != Py_None ? (int64_t) bu.n : 0, obu != Py_None ? bu.d() : nullptr, q[4],
                                     coarse, regel, w.d(), &code, 8, nw, &info, &cx);
        })) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: opt_weights%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    for (int i = 0; i < 8; ++i) warn.d()[i] = (double) nw[i];
    return Py_BuildValue("iis", code, info, code == 4 ? cx.msg : "");
}

// frontier(R, T, N, S, lo, hi, par, W, ret, vol, sharpe, keep, m, avol) -> (nneg, code, msg) (seit 1.7.0): par 3 =
// (ppy, n, risk_free), W n x N spaltenweise, keep int32 (0/1); mit Abbruchpruefung (GIL gehalten)
PyObject* r_frontier(PyObject*, PyObject* args) {
    PyObject *oR, *oS, *olo, *ohi, *opar, *oW, *oret, *ovol, *osh, *okeep, *om, *oav;
    Py_ssize_t T;
    int N;
    const char* fn = "frontier";
    if (!PyArg_ParseTuple(args, "OniOOOOOOOOOOO:frontier", &oR, &T, &N, &oS, &olo, &ohi, &opar, &oW, &oret, &ovol, &osh,
                          &okeep, &om, &oav)) return nullptr;
    ext::Buf R, S, lo, hi, par, W, ret, vol, sh, keep, m, av;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") || !ext::get(oS, S, 'd', false, fn, "S") ||
        !mat_dims(S, N, N, fn, "S") || !ext::get(olo, lo, 'd', false, fn, "lo", N) ||
        !ext::get(ohi, hi, 'd', false, fn, "hi", N) || !ext::get(opar, par, 'd', false, fn, "par", 3)) return nullptr;
    const double* q = par.d();
    if (!(q[1] >= 0) || q[1] > 9007199254740992.0) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: frontier: n");
        return nullptr;
    }
    const Py_ssize_t n = (Py_ssize_t) q[1];
    if (!ext::get(oW, W, 'd', true, fn, "W", n * N) || !ext::get(oret, ret, 'd', true, fn, "ret", n) ||
        !ext::get(ovol, vol, 'd', true, fn, "vol", n) || !ext::get(osh, sh, 'd', true, fn, "sharpe", n) ||
        !ext::get(okeep, keep, 'i', true, fn, "keep", n) || !ext::get(om, m, 'd', true, fn, "m", N) ||
        !ext::get(oav, av, 'd', true, fn, "avol", N)) return nullptr;
    bool ok = true;
    int code = 0;
    int64_t nneg = 0;
    std::vector<unsigned char> kp((size_t) n);
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::frontier(T, N, (int64_t) R.n, R.d(), (int64_t) S.n, S.d(), q[0], (int64_t) lo.n, lo.d(),
                                  (int64_t) hi.n, hi.d(), (int64_t) n, q[2], (int64_t) W.n, W.d(), ret.d(), vol.d(),
                                  sh.d(), kp.data(), m.d(), av.d(), &nneg, &code, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: frontier%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    for (Py_ssize_t k = 0; k < n; ++k) keep.i()[k] = kp[k];
    return Py_BuildValue("Lis", (long long) nneg, code, code == 4 ? cx.msg : "");
}

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)

PyObject* r_cvar(PyObject*, PyObject* args) {
    PyObject *oR, *olo, *ohi, *ow0, *osc, *oout;
    Py_ssize_t T;
    int N, maxit;
    double alpha, zeta0;
    const char* fn = "min_cvar_core";
    if (!PyArg_ParseTuple(args, "OnidOOOdOiO:min_cvar_core", &oR, &T, &N, &alpha, &olo, &ohi, &ow0, &zeta0,
                          &osc, &maxit, &oout)) return nullptr;
    ext::Buf R, lo, hi, w0, sc, out;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, N, fn, "R") ||
        !ext::get(olo, lo, 'd', false, fn, "lo") || !ext::get(ohi, hi, 'd', false, fn, "hi") ||
        !ext::get(ow0, w0, 'd', false, fn, "w0") || !ext::get(osc, sc, 'd', false, fn, "scales") ||
        !ext::get(oout, out, 'd', true, fn, "out", N + 1)) return nullptr;
    if (!need_len(lo, N, fn, "lo") || !need_len(hi, N, fn, "hi") || !need_len(w0, N, fn, "w0")) return nullptr;
    if (!ext::run([&] {
            ext::Vec x = simlev::min_cvar_core(ext::mat(R, T, N), alpha, ext::vec(lo), ext::vec(hi), ext::vec(w0),
                                               zeta0, ext::vec(sc), maxit);
            ext::put(out, x.ptr, x.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_boo.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts wie research_vec.
// ---------------------------------------------------------------------------

struct State {
    Py_buffer view;
    bool held = false;
    State() { std::memset(&view, 0, sizeof view); }
    ~State() { if (held) PyBuffer_Release(&view); }
};

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_por_scen.h"

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }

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
    st = sl_scen_ep_prep(&cx, T, K, (int64_t) (b[0].len / 8), (const double *) b[0].buf,
                         o[1] == Py_None ? NULL : (const double *) b[1].buf, (const unsigned char *) b[2].buf,
                         (int64_t) (b[3].len / 8), (const double *) b[3].buf, (double *) b[4].buf, (double *) b[5].buf,
                         (double *) b[6].buf, (unsigned char *) b[7].buf);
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
    st = sl_scen_ep_solve(&cx, T, K, (int64_t) (b[0].len / 8), (const double *) b[0].buf, nf, (int64_t) (b[1].len / 8),
                          (const double *) b[1].buf, (int) m, (const int32_t *) b[2].buf, (int64_t) (b[3].len / 4),
                          (const int32_t *) b[3].buf, (int64_t) (b[4].len / 4), (const int32_t *) b[4].buf,
                          (int64_t) (b[5].len / 8), (const double *) b[5].buf, (int64_t) (b[6].len / 8),
                          (const double *) b[6].buf, (int64_t) (b[7].len / 8), (const double *) b[7].buf,
                          (int64_t) (b[8].len / 8), (const double *) b[8].buf, (int64_t) (b[9].len / 8),
                          (const double *) b[9].buf, (int64_t) (b[10].len / 4), (const int32_t *) b[10].buf,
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
    st = sl_scen_wstats(&cx, T, K, ka, (int64_t) (b[0].len / 8), (const double *) b[0].buf, (const double *) b[1].buf,
                        (int64_t) (b[2].len / 8), (const double *) b[2].buf, (int64_t) (b[3].len / 8),
                        (double *) b[3].buf, (int64_t) (b[4].len / 8), (double *) b[4].buf, &cw);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(cw);
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef LBUF

#define PY_SSIZE_T_CLEAN

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)

/* slc_pf_cov(R, T, N, type, scale, S) -> (code, [Warnstellen], Text bei code 4) */
static PyObject *slc_pf_cov(PyObject *self, PyObject *args)
{
    PyObject *R, *S, *wl;
    Py_ssize_t T, N;
    int type, code = 0, w[16], nw = 0, st;
    double scale;
    Py_buffer vr = {}, vs = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OnnidO", &R, &T, &N, &type, &scale, &S)) return NULL;
    if (DBUF(R, &vr, 0, T * N, "R") < 0) return NULL;
    if (DBUF(S, &vs, 1, N * N, "S") < 0) { rel(&vr); return NULL; }
    ctx_init(&cx);
    st = sl_pf_cov(&cx, T, N, (int64_t) (vr.len / 8), (const double *) vr.buf, type, scale, (int64_t) (vs.len / 8),
                   (double *) vs.buf, &code, w, 16, &nw);
    rel(&vr); rel(&vs);
    if (finish(&cx, st) < 0) return NULL;
    if (nw > 16) nw = 16;
    wl = PyList_New(nw);
    if (!wl) return NULL;
    for (int i = 0; i < nw; i++) PyList_SET_ITEM(wl, i, PyLong_FromLong(w[i]));
    return Py_BuildValue("(iNs)", code, wl, code == 4 ? cx.msg : "");
}

/* slc_pf_risk_parity(S, b, w) -> (code, sqrt-Warnung, Zahl der log-Warnungen, Text bei code 4) */
static PyObject *slc_pf_risk_parity(PyObject *self, PyObject *args)
{
    PyObject *S, *b, *w;
    int code = 0, st;
    int64_t nw[2] = {0, 0};
    Py_ssize_t N;
    Py_buffer vs = {}, vb = {}, vw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &S, &b, &w)) return NULL;
    if (DBUF(b, &vb, 0, -1, "b") < 0) return NULL;
    N = vb.len / 8;
    if (DBUF(S, &vs, 0, N * N, "S") < 0) { rel(&vb); return NULL; }
    if (DBUF(w, &vw, 1, N, "w") < 0) { rel(&vb); rel(&vs); return NULL; }
    if (!int_ok(N, "sl_pf_risk_parity", "N")) { rel(&vb); rel(&vs); rel(&vw); return NULL; }
    ctx_init(&cx);
    st = sl_pf_risk_parity(&cx, (int) N, (int64_t) (vs.len / 8), (const double *) vs.buf, (int64_t) (vb.len / 8),
                           (const double *) vb.buf, (double *) vw.buf, &code, 2, nw);
    rel(&vb); rel(&vs); rel(&vw);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(iLLs)", code, (long long) nw[0], (long long) nw[1], code == 4 ? cx.msg : "");
}

/* slc_pf_hrp(S, w) -> (cov2cor-Warnung, code) */
static PyObject *slc_pf_hrp(PyObject *self, PyObject *args)
{
    PyObject *S, *w;
    int nwarn = 0, code = 0, st;
    Py_ssize_t N;
    Py_buffer vs = {}, vw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &S, &w)) return NULL;
    if (DBUF(w, &vw, 1, -1, "w") < 0) return NULL;
    N = vw.len / 8;
    if (DBUF(S, &vs, 0, N * N, "S") < 0) { rel(&vw); return NULL; }
    if (!int_ok(N, "sl_pf_hrp", "N")) { rel(&vw); rel(&vs); return NULL; }
    ctx_init(&cx);
    st = sl_pf_hrp(&cx, (int) N, (int64_t) (vs.len / 8), (const double *) vs.buf, (double *) vw.buf, &nwarn, &code);
    rel(&vs); rel(&vw);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(ii)", nwarn, code);
}

/* slc_pf_cpcv_masks(grp int32, combo int32, purge, embargo, test uint8, train uint8) -> None */
static PyObject *slc_pf_cpcv_masks(PyObject *self, PyObject *args)
{
    PyObject *g, *c, *te, *tr;
    long long purge, embargo;
    int st;
    Py_ssize_t T;
    Py_buffer vg = {}, vc = {}, vte = {}, vtr = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLLOO", &g, &c, &purge, &embargo, &te, &tr)) return NULL;
    if (hull_buf(g, &vg, 0, 4, "il", -1, "grp", 0) < 0) return NULL;
    T = vg.len / 4;
    if (hull_buf(c, &vc, 0, 4, "il", -1, "combo", 0) < 0) { rel(&vg); return NULL; }
    if (hull_buf(te, &vte, 1, 1, "B?", T, "test", 0) < 0) { rel(&vg); rel(&vc); return NULL; }
    if (hull_buf(tr, &vtr, 1, 1, "B?", T, "train", 0) < 0) { rel(&vg); rel(&vc); rel(&vte); return NULL; }
    if (!int_ok(vc.len / 4, "sl_pf_cpcv_masks", "k")) { rel(&vg); rel(&vc); rel(&vte); rel(&vtr); return NULL; }
    ctx_init(&cx);
    st = sl_pf_cpcv_masks(&cx, T, (const int32_t *) vg.buf, (int) (vc.len / 4), (const int32_t *) vc.buf, purge, embargo,
                          (unsigned char *) vte.buf, (unsigned char *) vtr.buf);
    rel(&vg); rel(&vc); rel(&vte); rel(&vtr);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF

extern "C" {

PyMethodDef simlev_ext_por_methods[] = {
    {"proj_box_simplex", r_proj, METH_VARARGS, "proj_box_simplex(v, lo, hi, out)"},
    {"qp_box_simplex", r_qp, METH_VARARGS, "qp_box_simplex(Q, nr, nc, cvec, lo, hi, w0, L, maxit, tol, out)"},
    {"opt_weights", r_opt_weights, METH_VARARGS, "opt_weights(R, T, N, S, mu, lo, hi, budget, par, w, warn): Gewichte von .opt_core"},
    {"frontier", r_frontier, METH_VARARGS, "frontier(R, T, N, S, lo, hi, par, W, ret, vol, sharpe, keep, m, avol): portfolio_frontier"},
    {"min_cvar_core", r_cvar, METH_VARARGS, "min_cvar_core(R, T, N, alpha, lo, hi, w0, zeta0, scales, maxit, out)"},
    {"slc_scen_ep_prep", slc_scen_ep_prep, METH_VARARGS,
     "slc_scen_ep_prep(X, T, K, prior, own, ctr, p, m0, sdc, flat)  (seit 1.7.0)"},
    {"slc_scen_ep_solve", slc_scen_ep_solve, METH_VARARGS,
     "slc_scen_ep_solve(X, T, K, F, nf, art, j1, j2, c1, c2, val, s1, s2, sg, p, regel, q, viol) -> (vmax, effn, code, conv)  (seit 1.7.0)"},
    {"slc_scen_wstats", slc_scen_wstats, METH_VARARGS, "slc_scen_wstats(X, T, K, ka, p, q, summ, R) -> cw  (seit 1.7.0)"},
    {"slc_pf_cov", slc_pf_cov, METH_VARARGS, "slc_pf_cov(R, T, N, type, scale, S) -> (code, warn, msg): Kovarianzschaetzer"},
    {"slc_pf_risk_parity", slc_pf_risk_parity, METH_VARARGS, "slc_pf_risk_parity(S, b, w) -> (code, nsqrt, nlog, msg)"},
    {"slc_pf_hrp", slc_pf_hrp, METH_VARARGS, "slc_pf_hrp(S, w) -> (warn, code): Hierarchical Risk Parity"},
    {"slc_pf_cpcv_masks", slc_pf_cpcv_masks, METH_VARARGS, "slc_pf_cpcv_masks(grp, combo, purge, embargo, test, train)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_tak.cpp -- Hüllen des Bereichs TAK im Modul simlev._ext (Methodentabelle simlev_ext_tak_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_tak_research.h nur fuer die Rechenart des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_tak_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_tak_research.h), je Rechenart eine Funktion
// mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _tak_tactical.py)
// ---------------------------------------------------------------------------

namespace {

// tak_equal_shares(n, out): gleiche Anteile 1 / n von tactical_blend (op 62 Art 3) -> out n
PyObject* py_tak_equal_shares(PyObject*, PyObject* args) {
    PyObject* oout;
    double n;
    if (!PyArg_ParseTuple(args, "dO:tak_equal_shares", &n, &oout)) return nullptr;
    const double par[2] = {3, n};
    return ext::rv_call("tak_equal_shares", 62, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_tsp_3(0, nullptr, 2, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_tak_tac.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

/* Puffer eines Aufrufs (am Ende alle freigegeben) */
struct TacBufs {
    Py_buffer b[24];
    int n = 0;
    ~TacBufs() { for (int i = 0; i < n; i++) rel(&b[i]); }
    /* art 'd' float64, 'i' int32, 'q' int64; opt: None erlaubt (NULL) */
    void *get(PyObject *o, int w, char art, const char *what, int64_t *len, int opt = 0)
    {
        Py_buffer *v = &b[n];
        const char *fm = art == 'd' ? "d" : art == 'i' ? "i" : "qlL";
        Py_ssize_t is = art == 'i' ? 4 : 8;
        if (opt && o == Py_None) { if (len) *len = 0; return (void *) this; }
        if (hull_buf(o, v, w, is, fm, -1, what, 0) < 0) return NULL;
        n++;
        if (len) *len = (int64_t) (v->len / is);
        return v->buf;
    }
};
#define OPTNULL(p, B) ((void *) (p) == (void *) &(B) ? NULL : (p))

/* Klasse-2-Größe aus einer 64-Bit-Länge als int: Bereich [0, 2^31 - 1] */
static int int_ok(int64_t v, const char *fn, const char *arg)
{
    if (v >= 0 && v <= 2147483647) return 1;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %lld außerhalb [0, 2147483647]", fn, arg, (long long) v);
    return 0;
}

/* Handelstage int32 (n) oder None (seit 1.7.0: Periodenenden am letzten Handelstag); *ok 0 bei Fehler */
static const int *tac_handel(PyObject *o, TacBufs &B, int64_t n, const char *what, int *ok)
{
    int64_t nh = 0;
    *ok = 1;
    if (o == Py_None) return NULL;
    const int *h = (const int *) B.get(o, 0, 'i', what, &nh);
    if (!h) { *ok = 0; return NULL; }
    if (nh != n) { PyErr_SetString(PyExc_TypeError, "interner Fehler: handel"); *ok = 0; return NULL; }
    return h;
}

/* slc_tac_weights(W (k, n) float64, out (k, n)) -> Zahl der Zeilen ohne positive Summe */
static PyObject *slc_tac_weights(PyObject *self, PyObject *args)
{
    PyObject *W, *out; long long n; int64_t nw = 0, no = 0, nb = 0; int st; sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OLO", &W, &n, &out)) return NULL;
    double *w = (double *) B.get(W, 0, 'd', "W", &nw), *o = w ? (double *) B.get(out, 1, 'd', "out", &no) : NULL;
    if (!o) return NULL;
    if (n < 0 || (n > 0 && nw % n) || no != nw) { PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_weights"); return NULL; }
    ctx_init(&cx);
    st = sl_tac_weights(&cx, n, n > 0 ? nw / n : 0, nw, w, no, o, &nb);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong(nb);
}

/* slc_tac_regime(cond (nr, n) float64, n, P (k, nr + 1) float64, regime int32 (n), W (k, n)) */
static PyObject *slc_tac_regime(PyObject *self, PyObject *args)
{
    PyObject *C, *P, *R, *W; long long n; int64_t nc = 0, np = 0, nrg = 0, nw = 0; int st; sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OLOOO", &C, &n, &P, &R, &W)) return NULL;
    double *c = (double *) B.get(C, 0, 'd', "cond", &nc);
    double *p = c ? (double *) B.get(P, 0, 'd', "P", &np) : NULL;
    int *rg = p ? (int *) B.get(R, 1, 'i', "regime", &nrg) : NULL;
    double *w = rg ? (double *) B.get(W, 1, 'd', "W", &nw) : NULL;
    if (!w) return NULL;
    int64_t nr = n > 0 ? nc / n : 0, k = nr + 1 > 0 ? np / (nr + 1) : 0;
    if (n < 1 || nr * n != nc || k * (nr + 1) != np || nrg != n || nw != n * k) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_regime"); return NULL;
    }
    ctx_init(&cx);
    st = sl_tac_regime(&cx, n, nr, nc, c, k, np, p, rg, nw, w);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_tac_rotation(day, unit, S (nall, n), ja, sj, cj int32, top, absolute, breadth, vol (na, n) | None, oa, so int32,
 *                  nout, H (nout, n), rows int64 (n)[, handel int32 (n) | None]) -> (nrows, code, aus_n, aus_row,
 *                  aus_asset, los_asset, can_n, can_row) */
static PyObject *slc_tac_rotation(PyObject *self, PyObject *args)
{
    PyObject *D, *S, *JA, *SJ, *CJ, *V, *OA, *SO, *H, *RW, *HD = Py_None; int hok;
    int unit, top, absolute, nout, code = 0, aus_a = 0, los_a = 0, st;
    double breadth;
    int64_t n = 0, ns_ = 0, na = 0, ns = 0, nc = 0, nv = 0, noa = 0, nso = 0, nh = 0, nrw = 0, nrows = 0, aus_n = 0, aus_row = 0;
    int64_t can_n = 0, can_row = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOOiidOOOiOO|O", &D, &unit, &S, &JA, &SJ, &CJ, &top, &absolute, &breadth, &V, &OA, &SO,
                          &nout, &H, &RW, &HD)) return NULL;
    double *d = (double *) B.get(D, 0, 'd', "day", &n);
    double *s = d ? (double *) B.get(S, 0, 'd', "S", &ns_) : NULL;
    int *ja = s ? (int *) B.get(JA, 0, 'i', "ja", &na) : NULL;
    int *sj = ja ? (int *) B.get(SJ, 0, 'i', "sj", &ns) : NULL;
    int *cj = sj ? (int *) B.get(CJ, 0, 'i', "cj", &nc) : NULL;
    double *v = cj ? (double *) B.get(V, 0, 'd', "vol", &nv, 1) : NULL;
    int *oa = v ? (int *) B.get(OA, 0, 'i', "oa", &noa) : NULL;
    int *so = oa ? (int *) B.get(SO, 0, 'i', "so", &nso) : NULL;
    double *h = so ? (double *) B.get(H, 1, 'd', "H", &nh) : NULL;
    int64_t *rw = h ? (int64_t *) B.get(RW, 1, 'q', "rows", &nrw) : NULL;
    if (!rw) return NULL;
    v = (double *) OPTNULL(v, B);
    if (n < 1 || ns_ % n || noa != na || nso != ns || nh != (int64_t) nout * n || nrw != n || (v && nv != na * n)) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_rotation"); return NULL;
    }
    const int *hh = tac_handel(HD, B, n, "handel", &hok);
    if (!hok) return NULL;
    if (!int_ok(na, "sl_tac_rotation", "na") || !int_ok(ns, "sl_tac_rotation", "ns") ||
        !int_ok(nc, "sl_tac_rotation", "nc")) return NULL;
    ctx_init(&cx);
    st = sl_tac_rotation(&cx, n, n, d, unit, hh ? n : 0, hh, ns_ / n, ns_, s, (int) na, ja, (int) ns, sj, (int) nc, cj,
                         top, absolute, breadth, v ? nv : 0, v, nout, noa, oa, nso, so, 0.0, nh, h, rw, &nrows, &code,
                         &aus_n, &aus_row, &aus_a, &los_a, &can_n, &can_row);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LiLLiiLL)", (long long) nrows, code, (long long) aus_n, (long long) aus_row, aus_a, los_a,
                         (long long) can_n, (long long) can_row);
}

/* slc_tac_risk_vol(K (k, n) float64, Wr (k, n), day, window, ppy_mode, ppy, measure, q, alpha, est, lambda,
 *                  rs, pr, move int32, vol, vol_move, handel int32 (n) | None (seit 1.7.0)) -> (ppy, code) */
static PyObject *slc_tac_risk_vol(PyObject *self, PyObject *args)
{
    PyObject *K, *WR, *D, *RS, *PR, *MV, *VO, *VM, *HD = Py_None;
    long long window; int mode, measure, est, st, code = 0; double ppy_in, q, alpha, lam, ppy = 0;
    int64_t nk = 0, nwr = 0, n = 0, l1 = 0, l2 = 0, l3 = 0, l4 = 0, l5 = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OOOLididdidOOOOO|O", &K, &WR, &D, &window, &mode, &ppy_in, &measure, &q, &alpha, &est,
                          &lam, &RS, &PR, &MV, &VO, &VM, &HD)) return NULL;
    double *k = (double *) B.get(K, 0, 'd', "K", &nk);
    double *wr = k ? (double *) B.get(WR, 0, 'd', "Wr", &nwr) : NULL;
    double *d = wr ? (double *) B.get(D, 0, 'd', "day", &n) : NULL;
    double *rs = d ? (double *) B.get(RS, 1, 'd', "rs", &l1) : NULL;
    double *pr = rs ? (double *) B.get(PR, 1, 'd', "pr", &l2) : NULL;
    int *mv = pr ? (int *) B.get(MV, 1, 'i', "move", &l3) : NULL;
    double *vo = mv ? (double *) B.get(VO, 1, 'd', "vol", &l4) : NULL;
    double *vm = vo ? (double *) B.get(VM, 1, 'd', "vol_move", &l5) : NULL;
    if (!vm) return NULL;
    int64_t l6 = n;
    const int *hd = NULL;
    if (HD != Py_None && !(hd = (const int *) B.get(HD, 0, 'i', "handel", &l6))) return NULL;
    if (n < 1 || nk != nwr || nk % n || l1 != n || l2 != n || l3 != n || l4 != n || l5 != n || l6 != n) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_risk_vol"); return NULL;
    }
    int64_t kk = nk / n;
    const double **kp = (const double **) PyMem_Malloc(sizeof(double *) * (size_t) (kk > 0 ? kk : 1));
    int64_t *kl = (int64_t *) PyMem_Malloc(sizeof(int64_t) * (size_t) (kk > 0 ? kk : 1));
    if (!kp || !kl) { PyMem_Free(kp); PyMem_Free(kl); return PyErr_NoMemory(); }
    /* Spalte j von K: Werte j n bis j n + n - 1 (kk n Werte, geprüft oben) */
    for (int64_t j = 0; j < kk; j++) { kp[j] = k + j * n; kl[j] = n; }
    ctx_init(&cx);
    st = sl_tac_risk_vol(&cx, n, kk, kk, kl, kp, nwr, wr, n, d, hd ? l6 : 0, hd, window, mode, ppy_in, measure, q,
                         alpha, est, lam, rs, pr, mv, &ppy, vo, vm, &code);
    PyMem_Free(kp); PyMem_Free(kl);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(di)", ppy, code);
}

/* slc_tac_exposure_tv(day, unit, vol, reference, target, pr, cushion, cushion_window, max_exposure, min_exposure,
 *                     exponent, risk_floor, expo, ref, cm | None[, handel int32 (n) | None]) -> code */
static PyObject *slc_tac_exposure_tv(PyObject *self, PyObject *args)
{
    PyObject *D, *VO, *PR, *EX, *RF, *CM, *HD = Py_None; int hok;
    int unit, reference, st, code = 0; long long cw; double target, cushion, mx, mn, ex, rfl;
    int64_t n = 0, l1 = 0, l2 = 0, l3 = 0, l4 = 0, l5 = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OiOidOdLddddOOO|O", &D, &unit, &VO, &reference, &target, &PR, &cushion, &cw, &mx, &mn, &ex,
                          &rfl, &EX, &RF, &CM, &HD)) return NULL;
    double *d = (double *) B.get(D, 0, 'd', "day", &n);
    double *vo = d ? (double *) B.get(VO, 0, 'd', "vol", &l1) : NULL;
    double *pr = vo ? (double *) B.get(PR, 0, 'd', "pr", &l2) : NULL;
    double *e = pr ? (double *) B.get(EX, 1, 'd', "expo", &l3) : NULL;
    double *rf = e ? (double *) B.get(RF, 1, 'd', "ref", &l4) : NULL;
    double *cm = rf ? (double *) B.get(CM, 1, 'd', "cm", &l5, 1) : NULL;
    if (!cm) return NULL;
    cm = (double *) OPTNULL(cm, B);
    if (l1 != n || l2 != n || l3 != n || l4 != n || (cm && l5 != n)) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_exposure_tv"); return NULL;
    }
    const int *hh = tac_handel(HD, B, n, "handel", &hok);
    if (!hok) return NULL;
    ctx_init(&cx);
    st = sl_tac_exposure_tv(&cx, n, d, unit, hh ? n : 0, hh, l1, vo, reference, target, l2, pr, cushion, cw, mx, mn, ex,
                            rfl, 0, NULL, 0, e, rf, cm, &code);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(code);
}

/* slc_tac_exposure_cv(day, unit, vol, vol_move, par float64 (10), fixed, grid int64 (n), th float64 (3 n), state int32,
 *                     expo[, handel int32 (n) | None]) -> (ng, code, jahre); th je Monatsende (lower, upper,
 *                     Vergleichswert) */
static PyObject *slc_tac_exposure_cv(PyObject *self, PyObject *args)
{
    PyObject *D, *VO, *VM, *PA, *GR, *TH, *SS, *EX, *HD = Py_None; int hok;
    int unit, fixed, st, code = 0; double jahre = 0;
    int64_t n = 0, l1 = 0, l2 = 0, l3 = 0, l4 = 0, l5 = 0, l6 = 0, l7 = 0, ng = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOiOOOO|O", &D, &unit, &VO, &VM, &PA, &fixed, &GR, &TH, &SS, &EX, &HD)) return NULL;
    double *d = (double *) B.get(D, 0, 'd', "day", &n);
    double *vo = d ? (double *) B.get(VO, 0, 'd', "vol", &l1) : NULL;
    double *vm = vo ? (double *) B.get(VM, 0, 'd', "vol_move", &l2) : NULL;
    double *p = vm ? (double *) B.get(PA, 0, 'd', "par", &l3) : NULL;
    int64_t *g = p ? (int64_t *) B.get(GR, 1, 'q', "grid", &l4) : NULL;
    double *th = g ? (double *) B.get(TH, 1, 'd', "th", &l5) : NULL;
    int *ss = th ? (int *) B.get(SS, 1, 'i', "state", &l6) : NULL;
    double *e = ss ? (double *) B.get(EX, 1, 'd', "expo", &l7) : NULL;
    if (!e) return NULL;
    if (l1 != n || l2 != n || l3 != 10 || l4 != n || l5 != 3 * n || l6 != n || l7 != n) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_exposure_cv"); return NULL;
    }
    const int *hh = tac_handel(HD, B, n, "handel", &hok);
    if (!hok) return NULL;
    ctx_init(&cx);
    st = sl_tac_exposure_cv(&cx, n, d, unit, hh ? n : 0, hh, l1, vo, l2, vm, p[0], p[1], p[2], p[3], p[4], p[5], p[6],
                            fixed, p[7], p[8], 0, NULL, 0, g, &ng, l5, th, ss, e, &code, &jahre);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Lid)", (long long) ng, code, jahre);
}

/* slc_tac_risk_weights(Wr (k, n), rs, expo, W (k + 1, n), regel = 0 (seit 1.7.0: 1 Ziel fuer das Depot)) */
static PyObject *slc_tac_risk_weights(PyObject *self, PyObject *args)
{
    PyObject *WR, *RS, *EX, *W; int st, regel = 0; int64_t nwr = 0, n = 0, l2 = 0, nw = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OOOO|i", &WR, &RS, &EX, &W, &regel)) return NULL;
    double *wr = (double *) B.get(WR, 0, 'd', "Wr", &nwr);
    double *rs = wr ? (double *) B.get(RS, 0, 'd', "rs", &n) : NULL;
    double *e = rs ? (double *) B.get(EX, 0, 'd', "expo", &l2) : NULL;
    double *w = e ? (double *) B.get(W, 1, 'd', "W", &nw) : NULL;
    if (!w) return NULL;
    if (n < 1 || nwr % n || l2 != n || nw != nwr + n) { PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_risk_weights"); return NULL; }
    ctx_init(&cx);
    st = sl_tac_risk_weights(&cx, n, nwr / n, nwr, wr, n, rs, l2, e, regel, nw, w);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_tac_blend(n, nout, col int32 (nt), share (nt), w (nt, n), W (nout, n)) */
static PyObject *slc_tac_blend(PyObject *self, PyObject *args)
{
    PyObject *CO, *SH, *WT, *W; long long n, nout; int st; int64_t nt = 0, l1 = 0, l2 = 0, l3 = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "LLOOOO", &n, &nout, &CO, &SH, &WT, &W)) return NULL;
    int *co = (int *) B.get(CO, 0, 'i', "col", &nt);
    double *sh = co ? (double *) B.get(SH, 0, 'd', "share", &l1) : NULL;
    double *wt = sh ? (double *) B.get(WT, 0, 'd', "w", &l2) : NULL;
    double *w = wt ? (double *) B.get(W, 1, 'd', "W", &l3) : NULL;
    if (!w) return NULL;
    if (n < 0 || l1 != nt || l2 != nt * n || l3 != nout * n) { PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_blend"); return NULL; }
    const double **wp = (const double **) PyMem_Malloc(sizeof(double *) * (size_t) (nt > 0 ? nt : 1));
    int64_t *wl = (int64_t *) PyMem_Malloc(sizeof(int64_t) * (size_t) (nt > 0 ? nt : 1));
    if (!wp || !wl) { PyMem_Free(wp); PyMem_Free(wl); return PyErr_NoMemory(); }
    /* Summand t: Werte t n bis t n + n - 1 von w (nt n Werte, geprüft oben) */
    for (int64_t t = 0; t < nt; t++) { wp[t] = wt + t * n; wl[t] = n; }
    ctx_init(&cx);
    st = sl_tac_blend(&cx, n, nout, nt, co, l1, sh, nt, wl, wp, l3, w);
    PyMem_Free(wp); PyMem_Free(wl);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_tac_glide(day, unit, f, t, s, e, W (k, n)[, handel int32 (n) | None]) */
static PyObject *slc_tac_glide(PyObject *self, PyObject *args)
{
    PyObject *D, *F, *T, *W, *HD = Py_None; int unit, st, hok; double s, e; int64_t n = 0, k = 0, l2 = 0, nw = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OiOOddO|O", &D, &unit, &F, &T, &s, &e, &W, &HD)) return NULL;
    double *d = (double *) B.get(D, 0, 'd', "day", &n);
    double *f = d ? (double *) B.get(F, 0, 'd', "f", &k) : NULL;
    double *t = f ? (double *) B.get(T, 0, 'd', "t", &l2) : NULL;
    double *w = t ? (double *) B.get(W, 1, 'd', "W", &nw) : NULL;
    if (!w) return NULL;
    if (l2 != k || nw != n * k) { PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_glide"); return NULL; }
    const int *hh = tac_handel(HD, B, n, "handel", &hok);
    if (!hok) return NULL;
    ctx_init(&cx);
    st = sl_tac_glide(&cx, n, d, unit, hh ? n : 0, hh, k, f, l2, t, s, e, nw, w);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_tac_lag(day, wday, Wall (k, nw), handel int32 (kh, n) | None, lag, rebal_unit, dca_day | None, W (k, n),
 *             change int32, ev int32, w0 (k)[, regel]) -> switches (-1 bei NA); regel 0 (1.6.6) oder 1 (seit 1.7.0) */
static PyObject *slc_tac_lag(PyObject *self, PyObject *args)
{
    PyObject *D, *WD, *WA, *HD, *DC, *W, *CH, *EV, *W0; long long lag; int ru, st, regel = 0;
    int64_t n = 0, nw = 0, nwa = 0, nh = 0, nd = 0, l1 = 0, l2 = 0, l3 = 0, l4 = 0, sw = 0;
    sl_ctx cx; TacBufs B; (void) self;
    if (!PyArg_ParseTuple(args, "OOOOLiOOOOO|i", &D, &WD, &WA, &HD, &lag, &ru, &DC, &W, &CH, &EV, &W0, &regel)) return NULL;
    double *d = (double *) B.get(D, 0, 'd', "day", &n);
    double *wd = d ? (double *) B.get(WD, 0, 'd', "wday", &nw) : NULL;
    double *wa = wd ? (double *) B.get(WA, 0, 'd', "Wall", &nwa) : NULL;
    int *hd = wa ? (int *) B.get(HD, 0, 'i', "handel", &nh, 1) : NULL;
    double *dc = hd ? (double *) B.get(DC, 0, 'd', "dca_day", &nd, 1) : NULL;
    double *w = dc ? (double *) B.get(W, 1, 'd', "W", &l1) : NULL;
    int *ch = w ? (int *) B.get(CH, 1, 'i', "change", &l2) : NULL;
    int *ev = ch ? (int *) B.get(EV, 1, 'i', "ev", &l3) : NULL;
    double *w0 = ev ? (double *) B.get(W0, 1, 'd', "w0", &l4) : NULL;
    if (!w0) return NULL;
    hd = (int *) OPTNULL(hd, B); dc = (double *) OPTNULL(dc, B);
    int64_t k = l4, kh = hd ? (n > 0 ? nh / n : 0) : 1;
    if (n < 1 || k < 1 || nwa != k * nw || l1 != k * n || l2 != n || l3 != n || (hd && kh * n != nh)) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: tac_lag"); return NULL;
    }
    ctx_init(&cx);
    st = sl_tac_lag(&cx, n, d, nw, wd, k, nwa, wa, kh, hd ? nh : 0, hd, lag, ru, dc ? nd : 0, dc ? nd : 0, dc, regel,
                    l1, w, ch, ev, &sw, w0, NULL);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong(sw);
}

}  /* extern "C" */

#undef OPTNULL

extern "C" {

PyMethodDef simlev_ext_tak_methods[] = {
    {"slc_tac_weights", slc_tac_weights, METH_VARARGS, "slc_tac_weights(W, n, out) -> Zahl der Zeilen ohne positive Summe"},
    {"slc_tac_regime", slc_tac_regime, METH_VARARGS, "slc_tac_regime(cond, n, P, regime, W)"},
    {"slc_tac_rotation", slc_tac_rotation, METH_VARARGS,
     "slc_tac_rotation(day, unit, S, ja, sj, cj, top, absolute, breadth, vol, oa, so, nout, H, rows) -> (nrows, code, aus_n, aus_row, aus_asset, los_asset, can_n, can_row)"},
    {"slc_tac_risk_vol", slc_tac_risk_vol, METH_VARARGS,
     "slc_tac_risk_vol(K, Wr, day, window, ppy_mode, ppy, measure, q, alpha, est, lambda, rs, pr, move, vol, vol_move) -> (ppy, code)"},
    {"slc_tac_exposure_tv", slc_tac_exposure_tv, METH_VARARGS,
     "slc_tac_exposure_tv(day, unit, vol, reference, target, pr, cushion, cushion_window, max_exposure, min_exposure, exponent, risk_floor, expo, ref, cm) -> code"},
    {"slc_tac_exposure_cv", slc_tac_exposure_cv, METH_VARARGS,
     "slc_tac_exposure_cv(day, unit, vol, vol_move, par, fixed, grid, th, state, expo) -> (ng, code, jahre)"},
    {"slc_tac_risk_weights", slc_tac_risk_weights, METH_VARARGS, "slc_tac_risk_weights(Wr, rs, expo, W)"},
    {"slc_tac_blend", slc_tac_blend, METH_VARARGS, "slc_tac_blend(n, nout, col, share, w, W)"},
    {"slc_tac_glide", slc_tac_glide, METH_VARARGS, "slc_tac_glide(day, unit, f, t, s, e, W)"},
    {"slc_tac_lag", slc_tac_lag, METH_VARARGS, "slc_tac_lag(day, wday, Wall, handel, lag, rebal_unit, dca_day, W, change, ev, w0) -> switches"},
    {"tak_equal_shares", py_tak_equal_shares, METH_VARARGS, "tak_equal_shares(n, out): op 62 Art 3"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_boo.cpp -- Hüllen des Bereichs BOO im Modul simlev._ext (Methodentabelle simlev_ext_boo_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_boo_bst.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, len, what) hull_buf((o), (v), 1, 1, "B?", (len), (what), 0)

/* Größe aus Py_ssize_t als int (kleine Anzahl): nur der Bereich der Umwandlung, alles Weitere prüft der Kern */
static int int_ok(Py_ssize_t v, const char *fn, const char *arg)
{
    if (v >= -2147483647 - 1 && v <= 2147483647) return 1;
    PyErr_Format(PyExc_ValueError, "interner Fehler: %s: %s = %zd außerhalb [-2147483648, 2147483647]", fn, arg, v);
    return 0;
}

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
    st = sl_bst_ess_alloc(&cx, m, (const double *) ve.buf, g == Py_None ? 0 : (int64_t) (vg.len / 4),
                          g == Py_None ? NULL : (const int32_t *) vg.buf, budget,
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
    st = sl_bst_fit_tail(&cx, n, (const double *) vx.buf, prob, left, regel, (int64_t) (vo.len / 8), (double *) vo.buf,
                         &meth, &ne, (unsigned char *) vm.buf, &code);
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
    st = sl_bst_tail_info(&cx, n, (const double *) vx.buf, prob, art, both, regel, (int64_t) (vol.len / 8),
                          (double *) vol.buf, (int64_t) (vor.len / 8), (double *) vor.buf,
                          (int64_t) (sizeof meth / sizeof meth[0]), meth, (int64_t) (sizeof ne / sizeof ne[0]), ne,
                          (unsigned char *) vml.buf, (unsigned char *) vmr.buf, (unsigned char *) vbk.buf, &code,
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
    st = sl_bst_regime_info(&cx, n, (const double *) vx.buf, day == Py_None ? 0 : (int64_t) (vd.len / 8),
                            day == Py_None ? NULL : (const double *) vd.buf, window, K, (double *) vv.buf,
                            (int32_t *) vr.buf, (int64_t) (vp.len / 8), (double *) vp.buf);
    rel(&vx); rel(&vd); rel(&vv); rel(&vr); rel(&vp);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_bst_ms_info(ex, reg int32, s2, om, al, be, ga, P, ar_gm, tvtp, unc_regel, mu, phi, lam, unc, delta, z, stat,
 * pool_n int64, h0 K x K, kenn 3) -> None (h0, kenn seit 1.7.1) */
static PyObject *slc_bst_ms_info(PyObject *self, PyObject *args)
{
    PyObject *in[8], *o[9], *pn;
    int ar, tv, ur, st, k;
    Py_buffer vi[8] = {}, vo[9] = {}, vp = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOOOOiiiOOOOOOOOOO", &in[0], &in[1], &in[2], &in[3], &in[4], &in[5], &in[6], &in[7],
                          &ar, &tv, &ur, &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &pn, &o[7], &o[8]))
        return NULL;
    if (DBUF(in[0], &vi[0], 0, -1, "ex") < 0) return NULL;
    const Py_ssize_t n = vi[0].len / 8;
    if (DBUF(in[3], &vi[3], 0, -1, "om") < 0) { rel(&vi[0]); return NULL; }
    const Py_ssize_t K = vi[3].len / 8;
    if (!int_ok(K, "sl_bst_ms_info", "K")) { rel(&vi[0]); rel(&vi[3]); return NULL; }
    const Py_ssize_t li[8] = {n, n, n, K, K, K, K, K * K}, lo[9] = {K, K, K, K, K * K, n, K, K * K, 3};
    int ok = 1;
    if (hull_buf(in[1], &vi[1], 0, 4, "il", n, "reg", 0) < 0) ok = 0;
    for (k = 2; ok && k < 8; k++) if (k != 3 && DBUF(in[k], &vi[k], 0, li[k], "ms_info") < 0) ok = 0;
    for (k = 0; ok && k < 9; k++) if (DBUF(o[k], &vo[k], 1, lo[k], "ms_info") < 0) ok = 0;
    if (ok && hull_buf(pn, &vp, 1, 8, "lq", K, "pool_n", 0) < 0) ok = 0;
    if (!ok) {
        for (k = 0; k < 8; k++) if (vi[k].obj) rel(&vi[k]);
        for (k = 0; k < 9; k++) if (vo[k].obj) rel(&vo[k]);
        if (vp.obj) rel(&vp);
        return NULL;
    }
    ctx_init(&cx);
    st = sl_bst_ms_info(&cx, n, (int) K, (const double *) vi[0].buf, (int64_t) (vi[1].len / 4),
                        (const int32_t *) vi[1].buf, (int64_t) (vi[2].len / 8), (const double *) vi[2].buf,
                        (const double *) vi[3].buf, (int64_t) (vi[4].len / 8), (const double *) vi[4].buf,
                        (int64_t) (vi[5].len / 8), (const double *) vi[5].buf, (int64_t) (vi[6].len / 8),
                        (const double *) vi[6].buf, (int64_t) (vi[7].len / 8), (const double *) vi[7].buf, ar, tv, ur,
                        (double *) vo[0].buf, (double *) vo[1].buf, (double *) vo[2].buf, (double *) vo[3].buf,
                        (int64_t) (vo[4].len / 8), (double *) vo[4].buf, (double *) vo[5].buf, (double *) vo[6].buf,
                        (int64_t *) vp.buf, (int64_t) (vo[7].len / 8), (double *) vo[7].buf, (int64_t) (vo[8].len / 8),
                        (double *) vo[8].buf);
    for (k = 0; k < 8; k++) rel(&vi[k]);
    for (k = 0; k < 9; k++) rel(&vo[k]);
    rel(&vp);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef BBUF

#define PY_SSIZE_T_CLEAN

#include "core/slc_gkx_ctx.h"
#include "core/slc_gzu_rng.h"
#include "core/slc_models.h"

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

static int get_state(bufs *B, PyObject *o, sl_rng *r, void **dst)
{
    Py_buffer *v = &B->b[B->nb];
    if (PyObject_GetBuffer(o, v, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return -1;
    B->nb++;
    if (v->len != 32) { PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben"); return -1; }
    memcpy(r->s, v->buf, 32);
    *dst = v->buf;
    return 0;
}

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* ── Backcast ── */

/* Daten der Zielfunktion: x (None: Regression), c1, c2 (None erlaubt), sp, dr, pos (int32, 1-basiert), logp */
typedef struct { int m, nobs; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos; } bc_in;

/* Problem (x, c1, c2, lev, sp, dr, pos, logp, objective, loss, horizon, hw) am Anfang der Argumente */
#define BC_PA(a) (a).m, (a).x, (a).c1, (a).c2, lev, (a).sp, (a).dr, (a).nobs, (a).pos, (a).logp, obj, loss, hor, hw, 0
#define BC_PARSE(fmt, ...) PyArg_ParseTuple(args, "OOOdOOOOiiid" fmt, &x, &c1, &c2, &lev, &sp, &dr, &pos, &logp, &obj, \
    &loss, &hor, &hw, __VA_ARGS__)

/* ── MS-GARCH, HMM ── */

/* ── Bootstrap-Kerne: erstes Argument der Zustand (32 Byte), Ausgaben vom Aufrufer ── */

#define BOOT_DONE(st)                                                    \
    do {                                                                 \
        if ((st) == SL_OK) memcpy(sdst, r.s, 32);                        \
        bufs_free(&B);                                                   \
        if (finish(&cx, (st)) < 0) return NULL;                          \
        Py_RETURN_NONE;                                                  \
    } while (0)

/* (state, out_int32, n_src) */
static PyObject *slc_boot_idx_iid(PyObject *self, PyObject *args)
{
    PyObject *s, *o;
    int st;
    Py_ssize_t nsrc, no;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; int32_t *op;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOn", &s, &o, &nsrc)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    op = (int32_t *) buf(&B, o, 1, 'i', -1, &no, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_boot_idx_iid(&cx, &r, (int64_t) nsrc, (int64_t) no, op);
    BOOT_DONE(st);
}

/* (state, out, n_src, block_length, circular) */
static PyObject *slc_boot_idx_block(PyObject *self, PyObject *args)
{
    PyObject *s, *o;
    int bl, circ, st;
    Py_ssize_t nsrc, no;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; int32_t *op;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnip", &s, &o, &nsrc, &bl, &circ)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    op = (int32_t *) buf(&B, o, 1, 'i', -1, &no, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_boot_idx_block(&cx, &r, (int64_t) nsrc, (int64_t) no, bl, circ, op);
    BOOT_DONE(st);
}

/* (state, out, n_src, L) */
static PyObject *slc_boot_idx_stationary(PyObject *self, PyObject *args)
{
    PyObject *s, *o;
    int st;
    double L;
    Py_ssize_t nsrc, no;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; int32_t *op;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnd", &s, &o, &nsrc, &L)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    op = (int32_t *) buf(&B, o, 1, 'i', -1, &no, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_boot_idx_stationary(&cx, &r, (int64_t) nsrc, (int64_t) no, L, op);
    BOOT_DONE(st);
}

/* (state, out, regimes_int32, K, trans) */
static PyObject *slc_boot_idx_regime(PyObject *self, PyObject *args)
{
    PyObject *s, *o, *rg, *tr;
    int K, st;
    Py_ssize_t no, n, ntr;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; int32_t *op; const int32_t *rp; const double *tp;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOiO", &s, &o, &rg, &K, &tr)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    op = (int32_t *) buf(&B, o, 1, 'i', -1, &no, "Ausgabe"); FAIL_IF(!op);
    rp = (const int32_t *) buf(&B, rg, 0, 'i', -1, &n, "regimes"); FAIL_IF(!rp);
    tp = (const double *) buf(&B, tr, 0, 'd', (Py_ssize_t) K * K, &ntr, "trans"); FAIL_IF(!tp);
    ctx_init(&cx);
    st = sl_boot_idx_regime(&cx, &r, (int64_t) n, rp, K, (int64_t) ntr, tp, (int64_t) no, op);
    BOOT_DONE(st);
}

/* (state, out, p_l, p_r, bulk, left, right) */
static PyObject *slc_boot_idx_tails(PyObject *self, PyObject *args)
{
    PyObject *s, *o, *bk, *lf, *rt;
    int st;
    double pl, pr;
    Py_ssize_t no, nb, nl, nr;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; int32_t *op; const int32_t *bp, *lp, *rp;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOddOOO", &s, &o, &pl, &pr, &bk, &lf, &rt)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    op = (int32_t *) buf(&B, o, 1, 'i', -1, &no, "Ausgabe"); FAIL_IF(!op);
    bp = (const int32_t *) buf(&B, bk, 0, 'i', -1, &nb, "bulk_idx"); FAIL_IF(!bp);
    lp = (const int32_t *) buf(&B, lf, 0, 'i', -1, &nl, "left_idx"); FAIL_IF(!lp);
    rp = (const int32_t *) buf(&B, rt, 0, 'i', -1, &nr, "right_idx"); FAIL_IF(!rp);
    ctx_init(&cx);
    st = sl_boot_idx_tails(&cx, &r, (int64_t) no, pl, pr, (int64_t) nb, bp, (int64_t) nl, lp, (int64_t) nr, rp, op);
    BOOT_DONE(st);
}

/* (state, ret (n x k spaltenweise), n, k, type, out) */
static PyObject *slc_boot_wild(PyObject *self, PyObject *args)
{
    PyObject *s, *x, *o;
    int k, type, st;
    Py_ssize_t n, nx, nop;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; const double *xp; double *op;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOniiO", &s, &x, &n, &k, &type, &o)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    xp = (const double *) buf(&B, x, 0, 'd', (Py_ssize_t) n * k, &nx, "returns"); FAIL_IF(!xp);
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) n * k, &nop, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_boot_wild(&cx, &r, (int64_t) n, k, (int64_t) nx, xp, type, (int64_t) nop, op);
    BOOT_DONE(st);
}

static PyObject *slc_boot_reset(PyObject *self, PyObject *args)
{
    PyObject *s, *x, *o;
    int k, st;
    double pb;
    Py_ssize_t n, nx, nop;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; const double *xp; double *op;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnidO", &s, &x, &n, &k, &pb, &o)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    xp = (const double *) buf(&B, x, 0, 'd', (Py_ssize_t) n * k, &nx, "returns"); FAIL_IF(!xp);
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) n * k, &nop, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_boot_reset(&cx, &r, (int64_t) n, k, (int64_t) nx, xp, pb, (int64_t) nop, op);
    BOOT_DONE(st);
}

/* (state, ret, n, k, base, n_out, par_l4, pool_l, par_r4, pool_r, bulk, out, idx) */
static PyObject *slc_boot_evt(PyObject *self, PyObject *args)
{
    PyObject *s, *x, *pl, *ql, *pr, *qr, *bk, *o, *ix;
    int k, base, joint, st;
    Py_ssize_t n, no, nl, nr, nb, nx, nop;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; const double *xp, *a, *b; const int32_t *lp, *rp, *bp; double *op; int32_t *ip;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOniipnOOOOOOO", &s, &x, &n, &k, &base, &joint, &no, &pl, &ql, &pr, &qr, &bk, &o, &ix))
        return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    xp = (const double *) buf(&B, x, 0, 'd', (Py_ssize_t) n * k, &nx, "returns"); FAIL_IF(!xp);
    a = D(pl, 4, "par_l"); FAIL_IF(!a);
    lp = (const int32_t *) buf(&B, ql, 0, 'i', -1, &nl, "pool_l"); FAIL_IF(!lp);
    b = D(pr, 4, "par_r"); FAIL_IF(!b);
    rp = (const int32_t *) buf(&B, qr, 0, 'i', -1, &nr, "pool_r"); FAIL_IF(!rp);
    bp = (const int32_t *) buf(&B, bk, 0, 'i', -1, &nb, "bulk_idx"); FAIL_IF(!bp);
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) no * k, &nop, "ret"); FAIL_IF(!op);
    ip = IW(ix, no, "idx"); FAIL_IF(!ip);
    ctx_init(&cx);
    st = sl_boot_evt(&cx, &r, (int64_t) n, k, (int64_t) nx, xp, base, joint, (int64_t) no, a[0], a[1], a[2], a[3],
                     (int64_t) nl, lp, b[0], b[1], b[2], b[3], (int64_t) nr, rp, (int64_t) nb, bp, (int64_t) nop, op, ip);
    BOOT_DONE(st);
}

/* Kopplung: (cols, mu, om, al, be, ratio, s2, z (n_src x m spaltenweise)) als Tupel; len[i] Länge von mu ... z */
typedef struct {
    int m; const int32_t *cols, *ratio; const double *mu, *om, *al, *be, *s2, *z; Py_ssize_t len[7];
} cross_args;

static int get_cross(bufs *Bp, PyObject *t, Py_ssize_t n_src, const char *fn, cross_args *c)
{
    PyObject *o[8];
    Py_ssize_t m;
    if (!PyArg_ParseTuple(t, "OOOOOOOO", &o[0], &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &o[7])) return -1;
    c->cols = (const int32_t *) buf(Bp, o[0], 0, 'i', -1, &m, "cross_cols"); if (!c->cols) return -1;
    if (!int_ok(m, fn, "m")) return -1;
    c->m = (int) m;
    if (!(c->mu = (const double *) buf(Bp, o[1], 0, 'd', m, &c->len[0], "cmu"))) return -1;
    if (!(c->om = (const double *) buf(Bp, o[2], 0, 'd', m, &c->len[1], "com"))) return -1;
    if (!(c->al = (const double *) buf(Bp, o[3], 0, 'd', m, &c->len[2], "cal"))) return -1;
    if (!(c->be = (const double *) buf(Bp, o[4], 0, 'd', m, &c->len[3], "cbe"))) return -1;
    if (!(c->ratio = (const int32_t *) buf(Bp, o[5], 0, 'i', m, &c->len[4], "cratio"))) return -1;
    if (!(c->s2 = (const double *) buf(Bp, o[6], 0, 'd', m, &c->len[5], "cs2"))) return -1;
    if (!(c->z = (const double *) buf(Bp, o[7], 0, 'd', m * n_src, &c->len[6], "z_cross"))) return -1;
    return 0;
}

/* Kopplung als Argumentfolge der Kerne (Länge vor jedem Feld) */
#define CROSS_ARGS(c) (c).m, (c).cols, (int64_t) (c).len[0], (c).mu, (int64_t) (c).len[1], (c).om, \
    (int64_t) (c).len[2], (c).al, (int64_t) (c).len[3], (c).be, (int64_t) (c).len[4], (c).ratio,    \
    (int64_t) (c).len[5], (c).s2, (int64_t) (c).len[6], (c).z

/* (state, n_out, base, k, garch6, z_base, valid, cross, out, idx) */
static PyObject *slc_boot_garch(PyObject *self, PyObject *args)
{
    PyObject *s, *g, *zb, *vl, *cr, *o, *ix;
    int base, k, st;
    Py_ssize_t no, ns, nv, nop;
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; const double *gp, *zp; const int32_t *vp; double *op; int32_t *ip;
    cross_args c;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniiOOOO!OO", &s, &no, &base, &k, &g, &zb, &vl, &PyTuple_Type, &cr, &o, &ix)) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    gp = D(g, 6, "garch"); FAIL_IF(!gp);
    zp = (const double *) buf(&B, zb, 0, 'd', -1, &ns, "z_base"); FAIL_IF(!zp);
    vp = (const int32_t *) buf(&B, vl, 0, 'i', -1, &nv, "valid"); FAIL_IF(!vp);
    FAIL_IF(get_cross(&B, cr, ns, "sl_boot_garch", &c) < 0);
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) no * k, &nop, "ret"); FAIL_IF(!op);
    ip = IW(ix, no, "idx"); FAIL_IF(!ip);
    ctx_init(&cx);
    st = sl_boot_garch(&cx, &r, (int64_t) no, base, k, gp[0], gp[1], gp[2], gp[3], gp[4], gp[5], (int64_t) ns, zp,
                       (int64_t) nv, vp,                       CROSS_ARGS(c), (int64_t) nop, op, ip);
    BOOT_DONE(st);
}

/* (state, n_out, base, k, K, mtuple(13), pool_off, pool_idx, z_base, cross, out, idx, regime, hoch); seit 1.7.1 mtuple
   mit h_start (K x K oder leer: stationärer Zustand wie bis 1.7.0) und vref (1 Wert), hoch 1 int32 */
static PyObject *slc_boot_ms_garch(PyObject *self, PyObject *args)
{
    PyObject *s, *mt, *po, *pi, *zb, *cr, *o, *ix, *rg, *ho, *mo[13];
    int base, k, K, st, i;
    Py_ssize_t no, ns, npi, nh, npo, nop, nvl[11];
    bufs B = {};
    sl_rng r; sl_ctx cx; void *sdst; const double *v[11], *zp, *hs = NULL, *vr; const int32_t *pop, *pip; double *op;
    int32_t *ip, *rp, *hp;
    cross_args c;
    (void) self;
    if (!PyArg_ParseTuple(args, "OniiiO!OOOO!OOOO", &s, &no, &base, &k, &K, &PyTuple_Type, &mt, &po, &pi, &zb,
                          &PyTuple_Type, &cr, &o, &ix, &rg, &ho)) return NULL;
    if (K < 1) { PyErr_SetString(PyExc_ValueError, "Anzahl Regime muss >= 1 sein"); return NULL; }
    if (!PyArg_ParseTuple(mt, "OOOOOOOOOOOOO", &mo[0], &mo[1], &mo[2], &mo[3], &mo[4], &mo[5], &mo[6], &mo[7], &mo[8],
                          &mo[9], &mo[10], &mo[11], &mo[12])) return NULL;
    FAIL_IF(get_state(&B, s, &r, &sdst) < 0);
    for (i = 0; i < 11; i++) {
        v[i] = (const double *) buf(&B, mo[i], 0, 'd', (i == 7 || i == 8) ? (Py_ssize_t) K * K : K, &nvl[i],
                                    "Regimeparameter");
        FAIL_IF(!v[i]);
    }
    nh = -1;
    hs = (const double *) buf(&B, mo[11], 0, 'd', -1, &nh, "h_start"); FAIL_IF(nh < 0);
    if (nh == 0) hs = NULL;
    else if (nh != (Py_ssize_t) K * K) { bufs_free(&B); PyErr_SetString(PyExc_ValueError, "interner Fehler: h_start muss K x K sein"); return NULL; }
    vr = D(mo[12], 1, "vref"); FAIL_IF(!vr);
    hp = IW(ho, 1, "hoch"); FAIL_IF(!hp);
    pop = (const int32_t *) buf(&B, po, 0, 'i', K + 1, &npo, "pool_off"); FAIL_IF(!pop);
    pip = (const int32_t *) buf(&B, pi, 0, 'i', -1, &npi, "pool_idx"); FAIL_IF(!pip);
    zp = (const double *) buf(&B, zb, 0, 'd', -1, &ns, "z_base"); FAIL_IF(!zp);
    FAIL_IF(get_cross(&B, cr, ns, "sl_boot_ms_garch", &c) < 0);
    if (pop[K] != npi) { bufs_free(&B); PyErr_SetString(PyExc_ValueError, "interner Fehler: Grenzen der Regime-Pools"); return NULL; }
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) no * k, &nop, "ret"); FAIL_IF(!op);
    ip = IW(ix, no, "idx"); FAIL_IF(!ip);
    rp = IW(rg, no, "regime"); FAIL_IF(!rp);
    ctx_init(&cx);
    st = sl_boot_ms_garch(&cx, &r, (int64_t) no, base, k, K, v[0], (int64_t) nvl[1], v[1], (int64_t) nvl[2], v[2],
                          (int64_t) nvl[3], v[3], (int64_t) nvl[4], v[4], (int64_t) nvl[5], v[5],
                          (int64_t) nvl[6], v[6], (int64_t) nvl[7], v[7], (int64_t) nvl[8], v[8],
                          (int64_t) nvl[9], v[9], (int64_t) nvl[10], v[10], hs ? (int64_t) nh : 0, hs, *vr,
                          (int64_t) npo, pop, (int64_t) npi, pip, (int64_t) ns, zp, CROSS_ARGS(c), (int64_t) nop, op, ip,
                          rp, hp);
    BOOT_DONE(st);
}

/* ── ohne Zufall ── */

static PyObject *slc_assign_regimes(PyObject *self, PyObject *args)
{
    PyObject *x, *t, *o;
    int st;
    Py_ssize_t n, nt;
    bufs B = {};
    const double *xp, *tp; int32_t *op; sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &x, &t, &o)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "vol"); FAIL_IF(!xp);
    tp = (const double *) buf(&B, t, 0, 'd', -1, &nt, "thresh"); FAIL_IF(!tp);
    op = IW(o, n, "Ausgabe"); FAIL_IF(!op);
    FAIL_IF(!int_ok(nt, "sl_assign_regimes", "nth"));
    ctx_init(&cx);
    st = sl_assign_regimes(&cx, (int64_t) n, xp, (int) nt, tp, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_estimate_trans_mat(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    int K, st;
    double a;
    Py_ssize_t n, nop;
    bufs B = {};
    const int32_t *xp; double *op; sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OidO", &x, &K, &a, &o)) return NULL;
    if (K < 1) { PyErr_SetString(PyExc_ValueError, "K muss >= 1 sein"); return NULL; }
    xp = (const int32_t *) buf(&B, x, 0, 'i', -1, &n, "regimes"); FAIL_IF(!xp);
    op = (double *) buf(&B, o, 1, 'd', (Py_ssize_t) K * K, &nop, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_estimate_trans_mat(&cx, (int64_t) n, xp, K, a, (int64_t) nop, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef D
#undef DW
#undef I
#undef IW
#undef FAIL_IF
#undef CROSS_ARGS
#undef BC_PA
#undef BC_PARSE
#undef BOOT_DONE
#undef B

#define PY_SSIZE_T_CLEAN

#include "core/slc_gpa_prep.h"

extern "C" {

static inline int buf_ext_slc_prep(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                      const char *what, int opt)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, opt); }

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_boot_path(ret (n_out, k) zeilenweise, idx int64 (n_out), aux (na, n_aux)|None, aux_ratio|None, aux_start|None,
 *               level int32 (na)|None, letf float64 (nL, 10), tage float64 (Kalendertage je Quellzeile)|None (seit
 *               1.7.0), start, P (k+nL+na, n_out+1), lv (na, n_out+1)|None)
 * -> True (gueltig) / False */
static PyObject *slc_boot_path(PyObject *self, PyObject *args)
{
    PyObject *ret, *idx, *aux, *ar, *as, *lev, *letf, *tg, *P, *lv;
    double start;
    Py_ssize_t n_out, k, na = 0, n_aux = 0, nL;
    Py_buffer br, bi, ba, bar, bas, blev, bl, btg, bP, blv;
    sl_letf *L = NULL;
    sl_ctx cx;
    int st, l;
    (void) self;
    if (!PyArg_ParseTuple(args, "nnOOOOOOOOdOO", &n_out, &k, &ret, &idx, &aux, &ar, &as, &lev, &letf, &tg, &start, &P, &lv))
        return NULL;
    memset(&br, 0, sizeof br); memset(&bi, 0, sizeof bi); memset(&ba, 0, sizeof ba); memset(&bar, 0, sizeof bar);
    memset(&bas, 0, sizeof bas); memset(&blev, 0, sizeof blev); memset(&bl, 0, sizeof bl); memset(&bP, 0, sizeof bP);
    memset(&blv, 0, sizeof blv); memset(&btg, 0, sizeof btg);
#define FAIL_REL() do { rel(&br); rel(&bi); rel(&ba); rel(&bar); rel(&bas); rel(&blev); rel(&bl); rel(&bP); rel(&blv); rel(&btg); } while (0)
    if (buf_ext_slc_prep(ret, &br, 0, 8, "d", "ret", 0) < 0 || buf_ext_slc_prep(idx, &bi, 0, 8, "qlL", "idx (int64)", 0) < 0 ||
        buf_ext_slc_prep(aux, &ba, 0, 8, "d", "aux", 1) < 0 || buf_ext_slc_prep(ar, &bar, 0, 8, "d", "aux_ratio", 1) < 0 ||
        buf_ext_slc_prep(as, &bas, 0, 8, "d", "aux_start", 1) < 0 || buf_ext_slc_prep(lev, &blev, 0, 4, "il", "level (int32)", 1) < 0 ||
        buf_ext_slc_prep(letf, &bl, 0, 8, "d", "letf", 0) < 0 || buf_ext_slc_prep(tg, &btg, 0, 8, "d", "tage", 1) < 0 ||
        buf_ext_slc_prep(P, &bP, 1, 8, "d", "P", 0) < 0 ||
        buf_ext_slc_prep(lv, &blv, 1, 8, "d", "lv", 1) < 0) { FAIL_REL(); return NULL; }
    nL = (Py_ssize_t) (N(bl) / 10);
    if (ba.obj) { na = (Py_ssize_t) N(blev); n_aux = na > 0 ? (Py_ssize_t) (N(ba) / na) : 0; }
    if (N(br) != (int64_t) n_out * k || N(bi) != n_out || nL * 10 != N(bl) || (ba.obj && n_aux * na != N(ba)) ||
        (bar.obj && N(bar) != N(ba)) || (bas.obj && N(bas) != na) ||
        N(bP) != (int64_t) (n_out + 1) * (k + nL + na) || (blv.obj && N(blv) != (int64_t) (n_out + 1) * na)) {
        FAIL_REL(); PyErr_SetString(PyExc_TypeError, "interner Fehler: boot_path Laengen"); return NULL;
    }
    if (!int_ok(k, "sl_boot_path", "k") || !int_ok(na, "sl_boot_path", "na") || !int_ok(nL, "sl_boot_path", "nL")) {
        FAIL_REL(); return NULL;
    }
    if (nL > 0) {
        const double *q = (const double *) bl.buf;
        L = (sl_letf *) PyMem_Malloc(sizeof(sl_letf) * (size_t) nL);
        if (!L) { FAIL_REL(); return PyErr_NoMemory(); }
        for (l = 0; l < nL; l++) {                 /* Zeile l: base, L, rate_col, rate, days_col, days, rb, tb, exp, spread */
            const double *z = q + 10 * l;
            L[l].base = (int) z[0]; L[l].L = z[1]; L[l].rate_col = (int) z[2]; L[l].rate = z[3];
            L[l].days_col = (int) z[4]; L[l].days = z[5]; L[l].rate_basis = z[6]; L[l].ter_basis = z[7];
            L[l].expense = z[8]; L[l].spread = z[9];
        }
    }
    /* ret kommt zeilenweise (n_out, k) wie aus numpy; der Kern erwartet spaltenweise */
    double *rt = (double *) PyMem_Malloc(sizeof(double) * (size_t) (n_out * k > 0 ? n_out * k : 1));
    if (!rt) { PyMem_Free(L); FAIL_REL(); return PyErr_NoMemory(); }
    for (Py_ssize_t i = 0; i < n_out; i++)
        for (Py_ssize_t j = 0; j < k; j++) rt[j * n_out + i] = ((const double *) br.buf)[i * k + j];
    ctx_init(&cx);
    st = sl_boot_path(&cx, n_out, (int) k, N(br), rt, N(bi), (const int64_t *) bi.buf, n_aux, (int) na,
                      ba.obj ? N(ba) : 0, ba.obj ? (const double *) ba.buf : NULL, bar.obj ? N(bar) : 0,
                      bar.obj ? (const double *) bar.buf : NULL, bas.obj ? N(bas) : 0,
                      bas.obj ? (const double *) bas.buf : NULL, blev.obj ? N(blev) : 0,
                      blev.obj ? (const int *) blev.buf : NULL, (int) nL, L, btg.obj ? (int64_t) N(btg) : 0,
                      btg.obj ? (const double *) btg.buf : NULL, start, N(bP), (double *) bP.buf,
                      blv.obj ? N(blv) : 0, blv.obj ? (double *) blv.buf : NULL);
    PyMem_Free(L);
    PyMem_Free(rt);
    FAIL_REL();
#undef FAIL_REL
    if (st < 0) { finish(&cx, -st); return NULL; }
    return PyBool_FromLong(st);
}

/* slc_boot_path_src (seit 1.6.3, sl_boot_path_src): wie slc_boot_path, statt (n_out, k, ret) die Quellrenditen src
 * (n_src x k, zeilenweise wie aus numpy, ohne Umordnung) und idx (n_out Zeilen, 1-basiert) fuer Renditen und
 * Zusatzreihen: (n_src, k, src, idx, aux, aux_ratio, aux_start, level, letf, tage, start, P, lv) -> True / False;
 * Bit fuer Bit wie slc_boot_path(n_out, k, src[idx - 1, :], idx, ...) */
static PyObject *slc_boot_path_src(PyObject *self, PyObject *args)
{
    PyObject *src, *idx, *aux, *ar, *as, *lev, *letf, *tg, *P, *lv;
    double start;
    Py_ssize_t n_src, k, n_out, na = 0, n_aux = 0, nL;
    Py_buffer br, bi, ba, bar, bas, blev, bl, btg, bP, blv;
    sl_letf *L = NULL;
    sl_ctx cx;
    int st, l;
    (void) self;
    if (!PyArg_ParseTuple(args, "nnOOOOOOOOdOO", &n_src, &k, &src, &idx, &aux, &ar, &as, &lev, &letf, &tg, &start, &P, &lv))
        return NULL;
    memset(&br, 0, sizeof br); memset(&bi, 0, sizeof bi); memset(&ba, 0, sizeof ba); memset(&bar, 0, sizeof bar);
    memset(&bas, 0, sizeof bas); memset(&blev, 0, sizeof blev); memset(&bl, 0, sizeof bl); memset(&bP, 0, sizeof bP);
    memset(&blv, 0, sizeof blv); memset(&btg, 0, sizeof btg);
#define FAIL_REL() do { rel(&br); rel(&bi); rel(&ba); rel(&bar); rel(&bas); rel(&blev); rel(&bl); rel(&bP); rel(&blv); rel(&btg); } while (0)
    if (buf_ext_slc_prep(src, &br, 0, 8, "d", "src", 0) < 0 || buf_ext_slc_prep(idx, &bi, 0, 8, "qlL", "idx (int64)", 0) < 0 ||
        buf_ext_slc_prep(aux, &ba, 0, 8, "d", "aux", 1) < 0 || buf_ext_slc_prep(ar, &bar, 0, 8, "d", "aux_ratio", 1) < 0 ||
        buf_ext_slc_prep(as, &bas, 0, 8, "d", "aux_start", 1) < 0 || buf_ext_slc_prep(lev, &blev, 0, 4, "il", "level (int32)", 1) < 0 ||
        buf_ext_slc_prep(letf, &bl, 0, 8, "d", "letf", 0) < 0 || buf_ext_slc_prep(tg, &btg, 0, 8, "d", "tage", 1) < 0 ||
        buf_ext_slc_prep(P, &bP, 1, 8, "d", "P", 0) < 0 ||
        buf_ext_slc_prep(lv, &blv, 1, 8, "d", "lv", 1) < 0) { FAIL_REL(); return NULL; }
    n_out = (Py_ssize_t) N(bi);
    nL = (Py_ssize_t) (N(bl) / 10);
    if (ba.obj) { na = (Py_ssize_t) N(blev); n_aux = na > 0 ? (Py_ssize_t) (N(ba) / na) : 0; }
    if (n_src < 0 || k < 0 || N(br) != (int64_t) n_src * k || nL * 10 != N(bl) || (ba.obj && n_aux * na != N(ba)) ||
        (bar.obj && N(bar) != N(ba)) || (bas.obj && N(bas) != na) ||
        N(bP) != (int64_t) (n_out + 1) * (k + nL + na) || (blv.obj && N(blv) != (int64_t) (n_out + 1) * na)) {
        FAIL_REL(); PyErr_SetString(PyExc_TypeError, "interner Fehler: boot_path_src Laengen"); return NULL;
    }
    if (!int_ok(k, "sl_boot_path_src", "k") || !int_ok(na, "sl_boot_path_src", "na") ||
        !int_ok(nL, "sl_boot_path_src", "nL")) {
        FAIL_REL(); return NULL;
    }
    if (nL > 0) {
        const double *q = (const double *) bl.buf;
        L = (sl_letf *) PyMem_Malloc(sizeof(sl_letf) * (size_t) nL);
        if (!L) { FAIL_REL(); return PyErr_NoMemory(); }
        for (l = 0; l < nL; l++) {                 /* Zeile l: base, L, rate_col, rate, days_col, days, rb, tb, exp, spread */
            const double *z = q + 10 * l;
            L[l].base = (int) z[0]; L[l].L = z[1]; L[l].rate_col = (int) z[2]; L[l].rate = z[3];
            L[l].days_col = (int) z[4]; L[l].days = z[5]; L[l].rate_basis = z[6]; L[l].ter_basis = z[7];
            L[l].expense = z[8]; L[l].spread = z[9];
        }
    }
    ctx_init(&cx);
    st = sl_boot_path_src(&cx, n_out, (int) k, N(br), (const double *) br.buf, n_src, k, 1, N(bi),
                          (const int64_t *) bi.buf, n_aux, (int) na, ba.obj ? N(ba) : 0,
                          ba.obj ? (const double *) ba.buf : NULL, bar.obj ? N(bar) : 0,
                          bar.obj ? (const double *) bar.buf : NULL, bas.obj ? N(bas) : 0,
                          bas.obj ? (const double *) bas.buf : NULL, blev.obj ? N(blev) : 0,
                          blev.obj ? (const int *) blev.buf : NULL, (int) nL, L, btg.obj ? (int64_t) N(btg) : 0,
                          btg.obj ? (const double *) btg.buf : NULL, start, N(bP), (double *) bP.buf,
                          blv.obj ? N(blv) : 0, blv.obj ? (double *) blv.buf : NULL);
    PyMem_Free(L);
    FAIL_REL();
#undef FAIL_REL
    if (st < 0) { finish(&cx, -st); return NULL; }
    return PyBool_FromLong(st);
}

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

}  /* extern "C" */

#undef N
#undef FAIL_REL
#undef FAIL_REL

extern "C" {

PyMethodDef simlev_ext_boo_methods[] = {
    {"slc_bst_ess_alloc", slc_bst_ess_alloc, METH_VARARGS, "slc_bst_ess_alloc(ess, group, budget, nv, wa, ns, total, weight) -> n_zero"},
    {"slc_bst_fit_tail", slc_bst_fit_tail, METH_VARARGS, "slc_bst_fit_tail(x, prob, left, regel, out, mask) -> (method, ne, code)"},
    {"slc_bst_tail_info", slc_bst_tail_info, METH_VARARGS, "slc_bst_tail_info(x, prob, art, both, regel, out_l, out_r, mask_l, mask_r, bulk) -> (meth_l, meth_r, ne_l, ne_r, code, seite)"},
    {"slc_bst_regime_info", slc_bst_regime_info, METH_VARARGS, "slc_bst_regime_info(x, day, window, K, vol, reg, P)"},
    {"slc_bst_ms_info", slc_bst_ms_info, METH_VARARGS, "slc_bst_ms_info(ex, reg, s2, om, al, be, ga, P, ar_gm, tvtp, unc_regel, mu, phi, lam, unc, delta, z, stat, pool_n)"},
    {"slc_boot_idx_iid", slc_boot_idx_iid, METH_VARARGS, "Bootstrap iid"},
    {"slc_boot_idx_block", slc_boot_idx_block, METH_VARARGS, "Bootstrap Blöcke"},
    {"slc_boot_idx_stationary", slc_boot_idx_stationary, METH_VARARGS, "Bootstrap stationär"},
    {"slc_boot_idx_regime", slc_boot_idx_regime, METH_VARARGS, "Bootstrap Regime"},
    {"slc_boot_idx_tails", slc_boot_idx_tails, METH_VARARGS, "Bootstrap Ränder"},
    {"slc_boot_wild", slc_boot_wild, METH_VARARGS, "Wild-Bootstrap"},
    {"slc_boot_reset", slc_boot_reset, METH_VARARGS, "Reset-Bootstrap"},
    {"slc_boot_evt", slc_boot_evt, METH_VARARGS, "EVT-Bootstrap"},
    {"slc_boot_garch", slc_boot_garch, METH_VARARGS, "GARCH-Bootstrap"},
    {"slc_boot_ms_garch", slc_boot_ms_garch, METH_VARARGS, "MS-GARCH-Bootstrap"},
    {"slc_assign_regimes", slc_assign_regimes, METH_VARARGS, "Regime über Schwellen"},
    {"slc_estimate_trans_mat", slc_estimate_trans_mat, METH_VARARGS, "Übergangsmatrix"},
    {"slc_boot_path", slc_boot_path, METH_VARARGS, "slc_boot_path(n_out, k, ret, idx, aux, aux_ratio, aux_start, level, letf, start, P, lv) -> gueltig"},
    {"slc_boot_path_src", slc_boot_path_src, METH_VARARGS,
     "slc_boot_path_src(n_src, k, src, idx, aux, aux_ratio, aux_start, level, letf, start, P, lv) -> gueltig (ret = src[idx - 1])"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

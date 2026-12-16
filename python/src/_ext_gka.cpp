/* python/src/_ext_gka.cpp -- Hüllen des Bereichs GKA im Modul simlev._ext (Methodentabelle simlev_ext_gka_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h nur fuer roll_mean_core, roll_max_core, roll_cov_core: die uebrigen statischen Kerne bleiben hier
 * ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif

/* Sicht des Bestands (roll_mean_core, roll_cov_core) auf einen Abschnitt; Ergebnis ist eine Sicht ext::Vec */
#define SIMLEV_IND_VIEW(p, n) (ext::Vec{nullptr, const_cast<double*>(p), (Py_ssize_t) (n)})
#define SIMLEV_IND_PTR(r) ((r).ptr)
#include "core/slk_ind_core.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

namespace {

PyObject* r_ind_mask(PyObject*, PyObject* args) {
    PyObject *ox, *of, *od, *omask, *ocnt, *oppy;
    int mode, regel;
    const char* fn = "ind_mask";
    if (!PyArg_ParseTuple(args, "OOOiiOOO:ind_mask", &ox, &of, &od, &mode, &regel, &omask, &ocnt, &oppy)) return nullptr;
    ext::Buf x, f, d, mask, cnt, ppy;
    if (!ext::get(ox, x, 'd', false, fn, "x")) return nullptr;
    if (of != Py_None && !ext::get(of, f, 'i', false, fn, "filled", x.n)) return nullptr;
    if (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", x.n)) return nullptr;
    if (omask == Py_None && (mode != simlev::ind::MASK_VEKTOR || regel != 0)) {
        PyErr_SetString(PyExc_ValueError, "ind_mask: mask fehlt");
        return nullptr;
    }
    if ((omask != Py_None && !ext::get(omask, mask, 'i', true, fn, "mask", x.n)) ||
        !ext::get(ocnt, cnt, 'd', true, fn, "counts", simlev::ind::Z_N) ||
        !ext::get(oppy, ppy, 'd', true, fn, "ppy", 1)) return nullptr;
    if (!ext::run([&] {
            int64_t c[simlev::ind::Z_N];
            simlev::ind::trading_mask(x.d(), x.n, of == Py_None ? 0 : (int64_t) f.n,
                                      of == Py_None ? nullptr : reinterpret_cast<const int32_t*>(f.i()),
                                      od == Py_None ? 0 : (int64_t) d.n, od == Py_None ? nullptr : d.d(), mode, regel,
                                      omask == Py_None ? nullptr : reinterpret_cast<int32_t*>(mask.i()),
                                      simlev::ind::Z_N, c, ppy.d());
            for (int k = 0; k < simlev::ind::Z_N; ++k) cnt.d()[k] = (double) c[k];
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_ind_mask_gemeinsam(PyObject*, PyObject* args) {
    PyObject *oX, *of, *oh, *od, *omask;
    Py_ssize_t k;
    int mode, regel;
    const char* fn = "ind_mask_gemeinsam";
    if (!PyArg_ParseTuple(args, "OnOOOiiO:ind_mask_gemeinsam", &oX, &k, &of, &oh, &od, &mode, &regel, &omask))
        return nullptr;
    ext::Buf X, f, h, d, mask;
    if (!ext::get(omask, mask, 'i', true, fn, "mask")) return nullptr;
    const Py_ssize_t m = mask.n;
    if (k < 0 || (oX != Py_None && !ext::get(oX, X, 'd', false, fn, "X", m * k)) ||
        (of != Py_None && !ext::get(of, f, 'i', false, fn, "filled", m * k)) ||
        (oh != Py_None && !ext::get(oh, h, 'i', false, fn, "hat", k)) ||
        (od != Py_None && !ext::get(od, d, 'd', false, fn, "day", m))) {
        if (!PyErr_Occurred()) PyErr_SetString(PyExc_ValueError, "ind_mask_gemeinsam: Abmessungen passen nicht");
        return nullptr;
    }
    if (!ext::run([&] {
            simlev::ind::trading_mask_gemeinsam(oX == Py_None ? 0 : (int64_t) X.n, oX == Py_None ? nullptr : X.d(), m,
                                                k, of == Py_None ? 0 : (int64_t) f.n,
                                                of == Py_None ? nullptr : reinterpret_cast<const int32_t*>(f.i()),
                                                oh == Py_None ? 0 : (int64_t) h.n,
                                                oh == Py_None ? nullptr : reinterpret_cast<const int32_t*>(h.i()),
                                                od == Py_None ? 0 : (int64_t) d.n, od == Py_None ? nullptr : d.d(),
                                                mode, regel, reinterpret_cast<int32_t*>(mask.i()));
        })) return nullptr;
    Py_RETURN_NONE;
}

}  // namespace

#undef SIMLEV_IND_VIEW
#undef SIMLEV_IND_PTR

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static inline int fbuf(PyObject *o, Py_buffer *v, int w, const char *what)
{ return hull_buf(o, v, w, 8, "d", -1, what, 0); }
static inline int ibuf(PyObject *o, Py_buffer *v, int w, const char *what)
{ return hull_buf(o, v, w, 8, "qlL", -1, what, 0); }

static PyObject *len_fehler(const char *what)
{
    PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat die falsche Laenge", what);
    return NULL;
}

/* slc_kal_period_last(day float64, unit, idx int64 (n)) -> Anzahl */
static PyObject *slc_kal_period_last(PyObject *self, PyObject *args)
{
    PyObject *day, *idx;
    int unit, st;
    int64_t m = 0;
    Py_buffer bd, bi;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &day, &unit, &idx)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (ibuf(idx, &bi, 1, "idx (int64)") < 0) { rel(&bd); return NULL; }
    if (N(bi) < N(bd)) { rel(&bd); rel(&bi); return len_fehler("idx"); }
    ctx_init(&cx);
    st = sl_kal_period_last(&cx, N(bd), (const double *) bd.buf, unit, (int64_t *) bi.buf, &m);
    rel(&bd); rel(&bi);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

/* slc_kal_add_months(day float64, k float64, out float64 (max(nd, nk) bzw. 0)) */
static PyObject *slc_kal_add_months(PyObject *self, PyObject *args)
{
    PyObject *day, *k, *out;
    int st;
    Py_buffer bd, bk, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &day, &k, &out)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (fbuf(k, &bk, 0, "k (float64)") < 0) { rel(&bd); return NULL; }
    if (fbuf(out, &bo, 1, "out (float64)") < 0) { rel(&bd); rel(&bk); return NULL; }
    if (N(bo) != ((N(bd) == 0 || N(bk) == 0) ? 0 : (N(bd) > N(bk) ? N(bd) : N(bk)))) {
        rel(&bd); rel(&bk); rel(&bo); return len_fehler("out");
    }
    ctx_init(&cx);
    st = sl_kal_add_months(&cx, N(bd), (const double *) bd.buf, N(bk), (const double *) bk.buf, N(bo), (double *) bo.buf);
    rel(&bd); rel(&bk); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_seq_month(day float64, k, unit, out float64 (n)): seq.Date(day, by = "k months|years", length.out = 2)[2]
 * (seit 1.7.0) */
static PyObject *slc_kal_seq_month(PyObject *self, PyObject *args)
{
    PyObject *day, *out;
    long long k;
    int unit, st;
    Py_buffer bd, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiO", &day, &k, &unit, &out)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (fbuf(out, &bo, 1, "out (float64)") < 0) { rel(&bd); return NULL; }
    if (N(bo) != N(bd)) { rel(&bd); rel(&bo); return len_fehler("out"); }
    ctx_init(&cx);
    st = sl_kal_seq_month(&cx, N(bd), (const double *) bd.buf, (int64_t) k, unit, (double *) bo.buf);
    rel(&bd); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_anniv_ends(day float64, step, idx int64 (n)) -> Anzahl */
static PyObject *slc_kal_anniv_ends(PyObject *self, PyObject *args)
{
    PyObject *day, *idx;
    int step, st;
    int64_t m = 0, zus = 0;
    Py_buffer bd, bi;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &day, &step, &idx)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (ibuf(idx, &bi, 1, "idx (int64)") < 0) { rel(&bd); return NULL; }
    if (N(bi) < N(bd)) { rel(&bd); rel(&bi); return len_fehler("idx"); }
    ctx_init(&cx);
    st = sl_kal_anniv_ends(&cx, N(bd), (const double *) bd.buf, step, (int64_t *) bi.buf, &m, &zus);
    rel(&bd); rel(&bi);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("LL", (long long) m, (long long) zus);
}

/* slc_kal_asof(t float64, x float64, vor, pos int64 (nx)); x NA -> -1 */
static PyObject *slc_kal_asof(PyObject *self, PyObject *args)
{
    PyObject *t, *x, *pos;
    int vor, st;
    Py_buffer bt, bx, bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOpO", &t, &x, &vor, &pos)) return NULL;
    if (fbuf(t, &bt, 0, "t (float64)") < 0) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) { rel(&bt); return NULL; }
    if (ibuf(pos, &bp, 1, "pos (int64)") < 0) { rel(&bt); rel(&bx); return NULL; }
    if (N(bp) != N(bx)) { rel(&bt); rel(&bx); rel(&bp); return len_fehler("pos"); }
    ctx_init(&cx);
    st = sl_kal_asof(&cx, N(bt), (const double *) bt.buf, N(bx), (const double *) bx.buf, vor, (int64_t *) bp.buf);
    rel(&bt); rel(&bx); rel(&bp);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_hold(n, rows float64, M float64 (nc, mr), out float64 (nc, n)) */
static PyObject *slc_kal_hold(PyObject *self, PyObject *args)
{
    PyObject *rows, *M, *out;
    long long n, mr;
    int st;
    Py_buffer br, bm, bo;
    sl_ctx cx;
    int64_t nc;
    (void) self;
    if (!PyArg_ParseTuple(args, "LOLOO", &n, &rows, &mr, &M, &out)) return NULL;
    if (fbuf(rows, &br, 0, "rows (float64)") < 0) return NULL;
    if (fbuf(M, &bm, 0, "M (float64)") < 0) { rel(&br); return NULL; }
    if (fbuf(out, &bo, 1, "out (float64)") < 0) { rel(&br); rel(&bm); return NULL; }
    nc = mr > 0 ? N(bm) / mr : (n > 0 ? N(bo) / n : 0);
    if (n < 0 || mr < 0 || (mr > 0 && nc * mr != N(bm)) || nc * n != N(bo)) {
        rel(&br); rel(&bm); rel(&bo); return len_fehler("M/out");
    }
    ctx_init(&cx);
    st = sl_kal_hold(&cx, (int64_t) n, N(br), (const double *) br.buf, (int64_t) mr, nc, N(bm), (const double *) bm.buf,
                     N(bo), (double *) bo.buf);
    rel(&br); rel(&bm); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_spalte(x float64, rolle, fuell, wert float64 (n)[, fehlt int32 (n) oder None]) */
static PyObject *slc_kal_spalte(PyObject *self, PyObject *args)
{
    PyObject *x, *w, *f = Py_None;
    int rolle, fuell, st;
    Py_buffer bx, bw, bf;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiiO|O", &x, &rolle, &fuell, &w, &f)) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) return NULL;
    if (fbuf(w, &bw, 1, "wert (float64)") < 0) { rel(&bx); return NULL; }
    if (hull_buf(f, &bf, 1, 4, "il", N(bx), "fehlt (int32)", 1) < 0) { rel(&bx); rel(&bw); return NULL; }
    if (N(bw) != N(bx)) { rel(&bx); rel(&bw); rel(&bf); return len_fehler("wert"); }
    ctx_init(&cx);
    st = sl_kal_spalte(&cx, N(bx), (const double *) bx.buf, rolle, fuell, (double *) bw.buf,
                       f == Py_None ? NULL : (int *) bf.buf);
    rel(&bx); rel(&bw); rel(&bf);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_ppy(day float64, zaehlt int32 (n) oder None, regel) -> float */
static PyObject *slc_kal_ppy(PyObject *self, PyObject *args)
{
    PyObject *day, *z;
    int regel, st;
    double ppy = 0;
    Py_buffer bd, bz;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOi", &day, &z, &regel)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (hull_buf(z, &bz, 0, 4, "il", N(bd), "zaehlt (int32)", 1) < 0) { rel(&bd); return NULL; }
    ctx_init(&cx);
    st = sl_kal_ppy(&cx, N(bd), (const double *) bd.buf, z == Py_None ? 0 : N(bz),
                    z == Py_None ? NULL : (const int *) bz.buf, regel, &ppy);
    rel(&bd); rel(&bz);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(ppy);
}

/* slc_kal_fenster(day float64, modus, breite, lo int64 (n)) */
static PyObject *slc_kal_fenster(PyObject *self, PyObject *args)
{
    PyObject *day, *lo;
    int modus, st;
    double breite;
    Py_buffer bd, bl;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OidO", &day, &modus, &breite, &lo)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (ibuf(lo, &bl, 1, "lo (int64)") < 0) { rel(&bd); return NULL; }
    if (N(bl) != N(bd)) { rel(&bd); rel(&bl); return len_fehler("lo"); }
    ctx_init(&cx);
    st = sl_kal_fenster(&cx, N(bd), (const double *) bd.buf, modus, breite, (int64_t *) bl.buf);
    rel(&bd); rel(&bl);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_pfadtage(start, daten float64 (nd) oder None, day float64 (n)) */
static PyObject *slc_kal_pfadtage(PyObject *self, PyObject *args)
{
    PyObject *day, *daten;
    double start;
    int st;
    Py_buffer bd, bt;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "dOO", &start, &daten, &day)) return NULL;
    memset(&bt, 0, sizeof bt);
    if (daten != Py_None && fbuf(daten, &bt, 0, "daten (float64)") < 0) return NULL;
    if (fbuf(day, &bd, 1, "day (float64)") < 0) { rel(&bt); return NULL; }
    ctx_init(&cx);
    st = sl_kal_pfadtage(&cx, N(bd), start, bt.obj ? N(bt) : 0, bt.obj ? (const double *) bt.buf : NULL,
                         (double *) bd.buf);
    rel(&bd); rel(&bt);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_termin(handel int32 (n * k) oder None, n, k, rows int64 (m) oder None (1 ... n), lag, eff int64 (m * k)) */
static PyObject *slc_kal_termin(PyObject *self, PyObject *args)
{
    PyObject *h, *rows, *eff;
    long long n, k, lag;
    int st;
    int64_t m;
    Py_buffer bh, br, be;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOLO", &h, &n, &k, &rows, &lag, &eff)) return NULL;
    if (n < 0 || k < 0) return len_fehler("n, k");
    if (hull_buf(h, &bh, 0, 4, "il", (Py_ssize_t) (n * k), "handel (int32)", 1) < 0) return NULL;
    if (hull_buf(rows, &br, 0, 8, "qlL", -1, "rows (int64)", 1) < 0) { rel(&bh); return NULL; }
    if (ibuf(eff, &be, 1, "eff (int64)") < 0) { rel(&bh); rel(&br); return NULL; }
    m = rows == Py_None ? (int64_t) n : N(br);
    if (N(be) != m * (int64_t) k) { rel(&bh); rel(&br); rel(&be); return len_fehler("eff"); }
    ctx_init(&cx);
    st = sl_kal_termin(&cx, (int64_t) n, (int64_t) k, h == Py_None ? 0 : N(bh),
                       h == Py_None ? NULL : (const int *) bh.buf, m, rows == Py_None ? NULL : (const int64_t *) br.buf,
                       (int64_t) lag, N(be), (int64_t *) be.buf);
    rel(&bh); rel(&br); rel(&be);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_raster(day float64 (n), X float64 (n * k, spaltenweise) oder None, k, zeile int64 (n) oder None, XG float64
 * (G * k) oder None, tage float64 (G) oder None) -> G (-1: kein Raster); seit 1.7.0, Stufenreihen auf allen
 * Kalendertagen; zeile 1-basiert */
static PyObject *slc_kal_raster(PyObject *self, PyObject *args)
{
    PyObject *day, *X, *zeile, *XG, *tage;
    long long k;
    int st;
    int64_t g = 0;
    Py_buffer bd, bx, bz, bg, bt;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLOOO", &day, &X, &k, &zeile, &XG, &tage)) return NULL;
    if (k < 0) return len_fehler("k");
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (hull_buf(X, &bx, 0, 8, "d", (Py_ssize_t) (N(bd) * (int64_t) k), "X (float64)", 1) < 0) { rel(&bd); return NULL; }
    if (hull_buf(zeile, &bz, 1, 8, "qlL", (Py_ssize_t) N(bd), "zeile (int64)", 1) < 0) { rel(&bd); rel(&bx); return NULL; }
    if (hull_buf(XG, &bg, 1, 8, "d", -1, "XG (float64)", 1) < 0) { rel(&bd); rel(&bx); rel(&bz); return NULL; }
    if (hull_buf(tage, &bt, 1, 8, "d", -1, "tage (float64)", 1) < 0) { rel(&bd); rel(&bx); rel(&bz); rel(&bg); return NULL; }
    ctx_init(&cx);
    st = sl_kal_raster(&cx, N(bd), (const double *) bd.buf, (int64_t) k, X == Py_None ? 0 : N(bx),
                       X == Py_None ? NULL : (const double *) bx.buf, &g, zeile == Py_None ? NULL : (int64_t *) bz.buf,
                       0, NULL, 0, NULL);
    if (st == SL_OK && g > 0 && XG != Py_None) {
        if (X == Py_None || N(bg) != g * (int64_t) k || tage == Py_None || N(bt) != g) {
            rel(&bd); rel(&bx); rel(&bz); rel(&bg); rel(&bt);
            return len_fehler("XG, tage");
        }
        st = sl_kal_raster(&cx, N(bd), (const double *) bd.buf, (int64_t) k, N(bx), (const double *) bx.buf, &g, NULL,
                           N(bg), (double *) bg.buf, N(bt), (double *) bt.buf);
    }
    rel(&bd); rel(&bx); rel(&bz); rel(&bg); rel(&bt);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) g);
}

/* ── Datenaufbereitung (seit 1.7.0; simlev/_kon_data_prep.py) ── */

/* slc_kal_kalender(art, len int64 (Quellen), tage float64, lo, hi, out float64 oder None) -> Anzahl (out None: Platz) */
static PyObject *slc_kal_kalender(PyObject *self, PyObject *args)
{
    PyObject *len, *tage, *out;
    int art, st;
    double lo, hi;
    int64_t m, i, tot = 0;
    Py_buffer bl, bt, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOddO", &art, &len, &tage, &lo, &hi, &out)) return NULL;
    if (ibuf(len, &bl, 0, "len (int64)") < 0) return NULL;
    if (fbuf(tage, &bt, 0, "tage (float64)") < 0) { rel(&bl); return NULL; }
    if (hull_buf(out, &bo, 1, 8, "d", -1, "out (float64)", 1) < 0) { rel(&bl); rel(&bt); return NULL; }
    for (i = 0; i < N(bl); i++) tot += ((const int64_t *) bl.buf)[i];
    if (tot != N(bt)) { rel(&bl); rel(&bt); rel(&bo); return len_fehler("tage"); }
    ctx_init(&cx);
    st = sl_kal_kalender(&cx, art, N(bl), (const int64_t *) bl.buf, N(bt), (const double *) bt.buf, lo, hi, 0, NULL,
                         &m);
    if (st == SL_OK && out != Py_None) {
        if (N(bo) < m) { rel(&bl); rel(&bt); rel(&bo); return len_fehler("out"); }
        st = sl_kal_kalender(&cx, art, N(bl), (const int64_t *) bl.buf, N(bt), (const double *) bt.buf, lo, hi, N(bo),
                             (double *) bo.buf, &m);
    }
    rel(&bl); rel(&bt); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

}  /* extern "C" */

#undef N

#define PY_SSIZE_T_CLEAN

#include "core/slc_gka_prep.h"

extern "C" {

static inline int buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                      const char *what, int opt)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, opt); }

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* slc_cal_index(day float64, d0, src int64 (nd)) */
static PyObject *slc_cal_index(PyObject *self, PyObject *args)
{
    PyObject *day, *src;
    double d0;
    Py_buffer bd, bs;
    sl_ctx cx;
    int st;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdO", &day, &d0, &src)) return NULL;
    if (buf(day, &bd, 0, 8, "d", "day (float64)", 0) < 0) return NULL;
    if (buf(src, &bs, 1, 8, "qlL", "src (int64)", 0) < 0) { rel(&bd); return NULL; }
    ctx_init(&cx);
    st = sl_cal_index(&cx, N(bd), (const double *) bd.buf, d0, N(bs), (int64_t *) bs.buf);
    rel(&bd); rel(&bs);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_cal_fill_real(src int64, x float64, out float64, locf) */
static PyObject *py_cal_fill_real(PyObject *self, PyObject *args)
{
    PyObject *src, *x, *out;
    int locf, st;
    Py_buffer bs, bx, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOp", &src, &x, &out, &locf)) return NULL;
    if (buf(src, &bs, 0, 8, "qlL", "src (int64)", 0) < 0) return NULL;
    if (buf(x, &bx, 0, 8, "d", "x (float64)", 0) < 0) { rel(&bs); return NULL; }
    if (buf(out, &bo, 1, 8, "d", "out (float64)", 0) < 0) { rel(&bs); rel(&bx); return NULL; }
    if (N(bo) != N(bs)) { rel(&bs); rel(&bx); rel(&bo); PyErr_SetString(PyExc_TypeError, "interner Fehler: cal_fill Laengen"); return NULL; }
    for (int64_t j = 0; j < N(bs); j++)
        if (((int64_t *) bs.buf)[j] >= N(bx)) { rel(&bs); rel(&bx); rel(&bo); PyErr_SetString(PyExc_TypeError, "interner Fehler: cal_fill Index"); return NULL; }
    ctx_init(&cx);
    st = sl_cal_fill_real(&cx, N(bs), (const int64_t *) bs.buf, N(bx), (const double *) bx.buf, locf,
                          (double *) bo.buf);
    rel(&bs); rel(&bx); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_qt_mt / slc_pt_mt (x, out, df, lower, nthreads) */
typedef int (*tmt_fn)(sl_ctx *, int64_t, const double *, double, int, double *, int);

}  /* extern "C" */

#undef N

#define PY_SSIZE_T_CLEAN

#include <math.h>

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

static PyObject *nomem(void) { return PyErr_NoMemory(); }

/* format.Date für einen Vektor: (days float64, fmts list[str | None][, digits_secs int]) -> list[str | None]
 * wie fmt._format_date_list (Länge max(n, nf) mit Wiederholung; NA, NaN, ±Inf, None und |Tage| >= 1e14 -> None).
 * digits_secs = getOption("digits.secs") für %OS ohne Ziffer (0..6); Ergebnis über 2048 Bytes ist wie in R
 * ein Fehler (ValueError "output string exceeded 2048 bytes"). */
static PyObject *slc_r_format_date(PyObject *self, PyObject *args)
{
    (void) self;
    PyObject *od, *of;
    int ds = 0;
    Py_buffer d = {};
    if (!PyArg_ParseTuple(args, "OO!|i", &od, &PyList_Type, &of, &ds)) return NULL;
    if (DBUF(od, &d, 0, -1, "days") < 0) return NULL;
    const double *z = (const double *) d.buf;
    const Py_ssize_t n = NITEMS(d), nf = PyList_GET_SIZE(of);
    const Py_ssize_t nout = n == 0 ? 0 : (n > nf ? n : nf);
    PyObject *out = PyList_New(nout);
    if (!out) { rel(&d); return NULL; }
    char sbuf[2048];
    for (Py_ssize_t i = 0; i < nout; i++) {
        const double zi = z[i % n];
        PyObject *f = nf ? PyList_GET_ITEM(of, i % nf) : Py_None;
        PyObject *r = NULL;
        if (zi != zi || f == Py_None || zi >= 1e14 || zi <= -1e14) {
            r = Py_None;
            Py_INCREF(r);
        } else {
            Py_ssize_t fl;
            const char *fs = PyUnicode_AsUTF8AndSize(f, &fl);
            if (!fs) { Py_DECREF(out); rel(&d); return NULL; }
            const int64_t len = sl_r_strftime((int64_t) floor(zi), fs, (int64_t) fl, ds, sbuf, (int64_t) sizeof sbuf);
            if (len == -2) {
                Py_DECREF(out);
                rel(&d);
                PyErr_SetString(PyExc_ValueError, "output string exceeded 2048 bytes");
                return NULL;
            }
            if (len == -3) { Py_DECREF(out); rel(&d); return nomem(); }
            if (len < 0) {
                r = Py_None;
                Py_INCREF(r);
            } else {
                r = PyUnicode_DecodeUTF8(sbuf, (Py_ssize_t) len, "strict");
            }
            if (!r) { Py_DECREF(out); rel(&d); return NULL; }
        }
        PyList_SET_ITEM(out, i, r);
    }
    rel(&d);
    return out;
}

/* as.Date(s, format = "%Y<sep>%m<sep>%d"): (s str, sep str) -> int | None */
static PyObject *slc_r_strptime_ymd(PyObject *self, PyObject *args)
{
    (void) self;
    const char *s, *sep;
    Py_ssize_t ls, lsep;
    if (!PyArg_ParseTuple(args, "s#s#", &s, &ls, &sep, &lsep)) return NULL;
    int64_t z;
    if (lsep != 1 || !sl_r_strptime_ymd(s, (int64_t) ls, sep[0], &z)) Py_RETURN_NONE;
    return PyLong_FromLongLong((long long) z);
}

/* weitere long-double-Wege (slc_gnu_rbase_num.cpp), wie Julia */

/* Kalender (seit 1.7.0; sl_r_civil_from_days, sl_r_days_from_civil, Hinnant): je Wert ein Kernaufruf.
 * slc_r_civil(z, y, m, d): int64-Felder gleicher Länge; slc_r_days(y, m, d, out); Einzelwerte über *1. */
static PyObject *slc_r_civil(PyObject *self, PyObject *args)
{
    PyObject *z, *y, *m, *d;
    Py_buffer vz = {}, vy = {}, vm = {}, vd = {};
    Py_ssize_t i, n;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOO", &z, &y, &m, &d)) return NULL;
    if (LBUF(z, &vz, 0, -1, "z") < 0) return NULL;
    n = NITEMS(vz);
    if (LBUF(y, &vy, 1, n, "y") < 0) { rel(&vz); return NULL; }
    if (LBUF(m, &vm, 1, n, "m") < 0) { rel(&vz); rel(&vy); return NULL; }
    if (LBUF(d, &vd, 1, n, "d") < 0) { rel(&vz); rel(&vy); rel(&vm); return NULL; }
    for (i = 0; i < n; i++) {
        int mm, dd;
        sl_r_civil_from_days(((const int64_t *) vz.buf)[i], (int64_t *) vy.buf + i, &mm, &dd);
        ((int64_t *) vm.buf)[i] = mm;
        ((int64_t *) vd.buf)[i] = dd;
    }
    rel(&vz); rel(&vy); rel(&vm); rel(&vd);
    Py_RETURN_NONE;
}

static PyObject *slc_r_days(PyObject *self, PyObject *args)
{
    PyObject *y, *m, *d, *o;
    Py_buffer vy = {}, vm = {}, vd = {}, vo = {};
    Py_ssize_t i, n;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOO", &y, &m, &d, &o)) return NULL;
    if (LBUF(y, &vy, 0, -1, "y") < 0) return NULL;
    n = NITEMS(vy);
    if (LBUF(m, &vm, 0, n, "m") < 0) { rel(&vy); return NULL; }
    if (LBUF(d, &vd, 0, n, "d") < 0) { rel(&vy); rel(&vm); return NULL; }
    if (LBUF(o, &vo, 1, n, "Ausgabe") < 0) { rel(&vy); rel(&vm); rel(&vd); return NULL; }
    for (i = 0; i < n; i++)
        ((int64_t *) vo.buf)[i] = sl_r_days_from_civil(((const int64_t *) vy.buf)[i], (int) ((const int64_t *) vm.buf)[i],
                                                       (int) ((const int64_t *) vd.buf)[i]);
    rel(&vy); rel(&vm); rel(&vd); rel(&vo);
    Py_RETURN_NONE;
}

static PyObject *slc_r_civil1(PyObject *self, PyObject *args)
{
    long long z;
    int64_t y;
    int m, d;
    (void) self;
    if (!PyArg_ParseTuple(args, "L", &z)) return NULL;
    sl_r_civil_from_days((int64_t) z, &y, &m, &d);
    return Py_BuildValue("(Lii)", (long long) y, m, d);
}

static PyObject *slc_r_days1(PyObject *self, PyObject *args)
{
    long long y;
    int m, d;
    (void) self;
    if (!PyArg_ParseTuple(args, "Lii", &y, &m, &d)) return NULL;
    return PyLong_FromLongLong((long long) sl_r_days_from_civil((int64_t) y, m, d));
}

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gka_methods[] = {
    {"ind_mask", r_ind_mask, METH_VARARGS,
     "ind_mask(x, filled, day, mode, regel, mask, counts, ppy): Handelstage einer Spalte"},
    {"ind_mask_gemeinsam", r_ind_mask_gemeinsam, METH_VARARGS,
     "ind_mask_gemeinsam(X, k, filled, hat, day, mode, regel, mask): gemeinsame Handelstage von k Spalten"},
    {"slc_kal_period_last", slc_kal_period_last, METH_VARARGS, "slc_kal_period_last(day, unit, idx) -> Anzahl"},
    {"slc_kal_add_months", slc_kal_add_months, METH_VARARGS, "slc_kal_add_months(day, k, out)"},
    {"slc_kal_seq_month", slc_kal_seq_month, METH_VARARGS, "slc_kal_seq_month(day, k, unit, out)"},
    {"slc_kal_anniv_ends", slc_kal_anniv_ends, METH_VARARGS, "slc_kal_anniv_ends(day, step, idx) -> Anzahl"},
    {"slc_kal_asof", slc_kal_asof, METH_VARARGS, "slc_kal_asof(t, x, vor, pos)"},
    {"slc_kal_hold", slc_kal_hold, METH_VARARGS, "slc_kal_hold(n, rows, mr, M, out)"},
    {"slc_kal_spalte", slc_kal_spalte, METH_VARARGS, "slc_kal_spalte(x, rolle, fuell, wert[, fehlt])"},
    {"slc_kal_ppy", slc_kal_ppy, METH_VARARGS, "slc_kal_ppy(day, zaehlt, regel) -> ppy"},
    {"slc_kal_fenster", slc_kal_fenster, METH_VARARGS, "slc_kal_fenster(day, modus, breite, lo)"},
    {"slc_kal_pfadtage", slc_kal_pfadtage, METH_VARARGS, "slc_kal_pfadtage(start, daten, day)"},
    {"slc_kal_termin", slc_kal_termin, METH_VARARGS, "slc_kal_termin(handel, n, k, rows, lag, eff)"},
    {"slc_kal_raster", slc_kal_raster, METH_VARARGS, "slc_kal_raster(day, X, k, zeile, XG, tage) -> G"},
    {"slc_kal_kalender", slc_kal_kalender, METH_VARARGS, "slc_kal_kalender(art, len, tage, lo, hi, out) -> Anzahl"},
    {"slc_cal_index", slc_cal_index, METH_VARARGS, "slc_cal_index(day, d0, src): Zeile je Kalendertag (-1 = keine)"},
    {"slc_cal_fill_real", py_cal_fill_real, METH_VARARGS, "slc_cal_fill_real(src, x, out, locf)"},
    {"slc_r_format_date", slc_r_format_date, METH_VARARGS, "slc_r_format_date(days, fmts[, digits_secs]) -> list (format.Date)"},
    {"slc_r_strptime_ymd", slc_r_strptime_ymd, METH_VARARGS, "slc_r_strptime_ymd(s, sep) -> Tage | None (as.Date)"},
    {"slc_r_civil", slc_r_civil, METH_VARARGS, "slc_r_civil(z, y, m, d): Tage -> (Jahr, Monat, Tag), int64"},
    {"slc_r_days", slc_r_days, METH_VARARGS, "slc_r_days(y, m, d, out): (Jahr, Monat, Tag) -> Tage, int64"},
    {"slc_r_civil1", slc_r_civil1, METH_VARARGS, "slc_r_civil1(z) -> (Jahr, Monat, Tag)"},
    {"slc_r_days1", slc_r_days1, METH_VARARGS, "slc_r_days1(y, m, d) -> Tage"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

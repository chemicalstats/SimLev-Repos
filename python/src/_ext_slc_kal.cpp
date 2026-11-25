/*
 * src/_ext_slc_kal.cpp -- Huellen der Kalender-, Fuell- und Haltebausteine (seit 1.6.7; core/slc_kal.h)
 *
 * Periodenschluessel und -enden (slc_kal_key, slc_kal_ym, slc_kal_period_last; simlev/tactical.py, withdrawal.py,
 * dependence.py, analysis_tests.py), Monatsaddition und Jahrestage (slc_kal_add_months, slc_kal_anniv_ends;
 * data_prep.py, withdrawal.py), Monate wie seq.Date (slc_kal_seq_month; sensitivity.py, seit 1.6.7), as-of, Halten,
 * match (slc_kal_asof, slc_kal_hold, slc_kal_match; backcast.py,
 * tactical.py, _util.py), Fuellen (slc_kal_spalte; backcast.py) und die Kalenderhilfen slc_kal_ppy, slc_kal_fenster,
 * slc_kal_pfadtage, slc_kal_termin (tactical.py), seit 1.6.7 die Datenaufbereitung (slc_kal_kalender, slc_kal_align_col,
 * slc_kal_macro, slc_kal_splice, slc_kal_umrechnen; data_prep.py). Ausgaben in vom Aufrufer angelegte numpy-Felder; Matrizen als C-Felder (Spalten, Zeilen) =
 * spaltenweise. Die Python-Seite prueft die Eingaben und baut die Ergebnisobjekte. Gegenstuecke: r/src/kal_r.cpp,
 * julia/src/slib_kal.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_kal.h"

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

/* slc_kal_key(day float64, unit, key int64 (n)) */
static PyObject *slc_kal_key(PyObject *self, PyObject *args)
{
    PyObject *day, *key;
    int unit, st;
    Py_buffer bd, bk;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &day, &unit, &key)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (ibuf(key, &bk, 1, "key (int64)") < 0) { rel(&bd); return NULL; }
    if (N(bk) != N(bd)) { rel(&bd); rel(&bk); return len_fehler("key"); }
    ctx_init(&cx);
    st = sl_kal_key(&cx, N(bd), (const double *) bd.buf, unit, (int64_t *) bk.buf);
    rel(&bd); rel(&bk);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_ym(day float64, y int64 (n), m int32 (n)) */
static PyObject *slc_kal_ym(PyObject *self, PyObject *args)
{
    PyObject *day, *y, *m;
    int st;
    Py_buffer bd, by, bm;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &day, &y, &m)) return NULL;
    if (fbuf(day, &bd, 0, "day (float64)") < 0) return NULL;
    if (ibuf(y, &by, 1, "y (int64)") < 0) { rel(&bd); return NULL; }
    if (hull_buf(m, &bm, 1, 4, "il", N(bd), "m (int32)", 0) < 0) { rel(&bd); rel(&by); return NULL; }
    if (N(by) != N(bd)) { rel(&bd); rel(&by); rel(&bm); return len_fehler("y"); }
    ctx_init(&cx);
    st = sl_kal_ym(&cx, N(bd), (const double *) bd.buf, (int64_t *) by.buf, (int *) bm.buf);
    rel(&bd); rel(&by); rel(&bm);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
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
 * (seit 1.6.7) */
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
    st = sl_kal_hold(&cx, (int64_t) n, N(br), (const double *) br.buf, (int64_t) mr, nc, (const double *) bm.buf,
                     (double *) bo.buf);
    rel(&br); rel(&bm); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_match(x float64, table float64, pos int64 (nx)); 0 = kein Treffer */
static PyObject *slc_kal_match(PyObject *self, PyObject *args)
{
    PyObject *x, *tb, *pos;
    int st;
    Py_buffer bx, bt, bp;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOO", &x, &tb, &pos)) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) return NULL;
    if (fbuf(tb, &bt, 0, "table (float64)") < 0) { rel(&bx); return NULL; }
    if (ibuf(pos, &bp, 1, "pos (int64)") < 0) { rel(&bx); rel(&bt); return NULL; }
    if (N(bp) != N(bx)) { rel(&bx); rel(&bt); rel(&bp); return len_fehler("pos"); }
    ctx_init(&cx);
    st = sl_kal_match(&cx, N(bx), (const double *) bx.buf, N(bt), (const double *) bt.buf, (int64_t *) bp.buf);
    rel(&bx); rel(&bt); rel(&bp);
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
    st = sl_kal_ppy(&cx, N(bd), (const double *) bd.buf, z == Py_None ? NULL : (const int *) bz.buf, regel, &ppy);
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
    st = sl_kal_termin(&cx, (int64_t) n, (int64_t) k, h == Py_None ? NULL : (const int *) bh.buf, m,
                       rows == Py_None ? NULL : (const int64_t *) br.buf, (int64_t) lag, (int64_t *) be.buf);
    rel(&bh); rel(&br); rel(&be);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_kal_raster(day float64 (n), X float64 (n * k, spaltenweise) oder None, k, zeile int64 (n) oder None, XG float64
 * (G * k) oder None, tage float64 (G) oder None) -> G (-1: kein Raster); seit 1.6.7, Stufenreihen auf allen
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
    st = sl_kal_raster(&cx, N(bd), (const double *) bd.buf, (int64_t) k, X == Py_None ? NULL : (const double *) bx.buf,
                       &g, zeile == Py_None ? NULL : (int64_t *) bz.buf, NULL, NULL);
    if (st == SL_OK && g > 0 && XG != Py_None) {
        if (X == Py_None || N(bg) != g * (int64_t) k || tage == Py_None || N(bt) != g) {
            rel(&bd); rel(&bx); rel(&bz); rel(&bg); rel(&bt);
            return len_fehler("XG, tage");
        }
        st = sl_kal_raster(&cx, N(bd), (const double *) bd.buf, (int64_t) k, (const double *) bx.buf, &g, NULL,
                           (double *) bg.buf, (double *) bt.buf);
    }
    rel(&bd); rel(&bx); rel(&bz); rel(&bg); rel(&bt);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) g);
}

/* ── Datenaufbereitung (seit 1.6.7; simlev/data_prep.py) ── */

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
    st = sl_kal_kalender(&cx, art, N(bl), (const int64_t *) bl.buf, (const double *) bt.buf, lo, hi, NULL, &m);
    if (st == SL_OK && out != Py_None) {
        if (N(bo) < m) { rel(&bl); rel(&bt); rel(&bo); return len_fehler("out"); }
        st = sl_kal_kalender(&cx, art, N(bl), (const int64_t *) bl.buf, (const double *) bt.buf, lo, hi,
                             (double *) bo.buf, &m);
    }
    rel(&bl); rel(&bt); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) m);
}

/* slc_kal_align_col(dates, fdates, fvals float64, rolle, fuell, von, bis, max_gap, out float64 (n), filled int32 (n))
 * -> Zahl der langen Luecken */
static PyObject *slc_kal_align_col(PyObject *self, PyObject *args)
{
    PyObject *d, *fd, *fv, *out, *fl;
    int rolle, fuell, st;
    double von, bis, mg;
    int64_t nl = 0;
    Py_buffer bd, bfd, bfv, bo, bf;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOiidddOO", &d, &fd, &fv, &rolle, &fuell, &von, &bis, &mg, &out, &fl)) return NULL;
    if (fbuf(d, &bd, 0, "dates (float64)") < 0) return NULL;
    if (fbuf(fd, &bfd, 0, "fdates (float64)") < 0) { rel(&bd); return NULL; }
    if (fbuf(fv, &bfv, 0, "fvals (float64)") < 0) { rel(&bd); rel(&bfd); return NULL; }
    if (hull_buf(out, &bo, 1, 8, "d", N(bd), "out (float64)", 0) < 0) { rel(&bd); rel(&bfd); rel(&bfv); return NULL; }
    if (hull_buf(fl, &bf, 1, 4, "il", N(bd), "filled (int32)", 0) < 0) { rel(&bd); rel(&bfd); rel(&bfv); rel(&bo); return NULL; }
    if (N(bfv) != N(bfd)) { rel(&bd); rel(&bfd); rel(&bfv); rel(&bo); rel(&bf); return len_fehler("fvals"); }
    ctx_init(&cx);
    st = sl_kal_align_col(&cx, N(bd), (const double *) bd.buf, N(bfd), (const double *) bfd.buf, (const double *) bfv.buf,
                          rolle, fuell, von, bis, mg, 1 /* seit 1.6.7: per Datum */, (double *) bo.buf, (int *) bf.buf,
                          &nl);
    rel(&bd); rel(&bfd); rel(&bfv); rel(&bo); rel(&bf);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) nl);
}

/* slc_kal_macro(md, v float64 (k), periods (0 = schaetzen), transform, avail float64 (k) oder None, lag, unit, dates
 * float64, out float64 (n)) -> verwendete Perioden je Jahr */
static PyObject *slc_kal_macro(PyObject *self, PyObject *args)
{
    PyObject *md, *v, *av, *d, *out;
    long long per;
    int tf, unit, st;
    double lag;
    int64_t po = 0;
    Py_buffer bm, bv, ba, bd, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLiOdiOO", &md, &v, &per, &tf, &av, &lag, &unit, &d, &out)) return NULL;
    if (fbuf(md, &bm, 0, "md (float64)") < 0) return NULL;
    if (hull_buf(v, &bv, 0, 8, "d", N(bm), "v (float64)", 0) < 0) { rel(&bm); return NULL; }
    if (hull_buf(av, &ba, 0, 8, "d", N(bm), "avail (float64)", 1) < 0) { rel(&bm); rel(&bv); return NULL; }
    if (fbuf(d, &bd, 0, "dates (float64)") < 0) { rel(&bm); rel(&bv); rel(&ba); return NULL; }
    if (hull_buf(out, &bo, 1, 8, "d", N(bd), "out (float64)", 0) < 0) { rel(&bm); rel(&bv); rel(&ba); rel(&bd); return NULL; }
    ctx_init(&cx);
    st = sl_kal_macro(&cx, N(bm), (const double *) bm.buf, (const double *) bv.buf, (int64_t) per, tf,
                      av == Py_None ? NULL : (const double *) ba.buf, lag, unit, N(bd), (const double *) bd.buf,
                      (double *) bo.buf, NULL, NULL, &po);
    rel(&bm); rel(&bv); rel(&ba); rel(&bd); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) po);
}

/* slc_kal_splice(V float64 (nc, n), Fl int32 (nc, n) oder None, n, lv float64 (n), src int32 (n)) -> erste Zeile (0 =
 * keine) */
static PyObject *slc_kal_splice(PyObject *self, PyObject *args)
{
    PyObject *V, *Fl, *lv, *src;
    long long n;
    int st;
    int64_t a = 0, nc;
    Py_buffer bV, bF, bl, bs;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLOO", &V, &Fl, &n, &lv, &src)) return NULL;
    if (n < 0) return len_fehler("n");
    if (fbuf(V, &bV, 0, "V (float64)") < 0) return NULL;
    nc = n > 0 ? N(bV) / (int64_t) n : 0;
    if (n == 0 || nc * (int64_t) n != N(bV) || nc < 1) { rel(&bV); return len_fehler("V"); }
    if (hull_buf(Fl, &bF, 0, 4, "il", N(bV), "Fl (int32)", 1) < 0) { rel(&bV); return NULL; }
    if (hull_buf(lv, &bl, 1, 8, "d", (Py_ssize_t) n, "lv (float64)", 0) < 0) { rel(&bV); rel(&bF); return NULL; }
    if (hull_buf(src, &bs, 1, 4, "il", (Py_ssize_t) n, "src (int32)", 0) < 0) { rel(&bV); rel(&bF); rel(&bl); return NULL; }
    ctx_init(&cx);
    st = sl_kal_splice(&cx, (int64_t) n, nc, (const double *) bV.buf, Fl == Py_None ? NULL : (const int *) bF.buf,
                       (double *) bl.buf, (int *) bs.buf, &a);
    rel(&bV); rel(&bF); rel(&bl); rel(&bs);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) a);
}

/* slc_kal_umrechnen(x, f float64 (n), modus, fb, out float64 (n)) */
static PyObject *slc_kal_umrechnen(PyObject *self, PyObject *args)
{
    PyObject *x, *f, *out;
    int modus, st;
    double fb;
    Py_buffer bx, bf, bo;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOidO", &x, &f, &modus, &fb, &out)) return NULL;
    if (fbuf(x, &bx, 0, "x (float64)") < 0) return NULL;
    if (hull_buf(f, &bf, 0, 8, "d", N(bx), "f (float64)", 0) < 0) { rel(&bx); return NULL; }
    if (hull_buf(out, &bo, 1, 8, "d", N(bx), "out (float64)", 0) < 0) { rel(&bx); rel(&bf); return NULL; }
    ctx_init(&cx);
    st = sl_kal_umrechnen(&cx, N(bx), (const double *) bx.buf, (const double *) bf.buf, modus, fb, (double *) bo.buf);
    rel(&bx); rel(&bf); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

PyMethodDef simlev_ext_slc_kal_methods[] = {
    {"slc_kal_key", slc_kal_key, METH_VARARGS, "slc_kal_key(day, unit, key)"},
    {"slc_kal_ym", slc_kal_ym, METH_VARARGS, "slc_kal_ym(day, y, m)"},
    {"slc_kal_period_last", slc_kal_period_last, METH_VARARGS, "slc_kal_period_last(day, unit, idx) -> Anzahl"},
    {"slc_kal_add_months", slc_kal_add_months, METH_VARARGS, "slc_kal_add_months(day, k, out)"},
    {"slc_kal_seq_month", slc_kal_seq_month, METH_VARARGS, "slc_kal_seq_month(day, k, unit, out)"},
    {"slc_kal_anniv_ends", slc_kal_anniv_ends, METH_VARARGS, "slc_kal_anniv_ends(day, step, idx) -> Anzahl"},
    {"slc_kal_asof", slc_kal_asof, METH_VARARGS, "slc_kal_asof(t, x, vor, pos)"},
    {"slc_kal_hold", slc_kal_hold, METH_VARARGS, "slc_kal_hold(n, rows, mr, M, out)"},
    {"slc_kal_match", slc_kal_match, METH_VARARGS, "slc_kal_match(x, table, pos)"},
    {"slc_kal_spalte", slc_kal_spalte, METH_VARARGS, "slc_kal_spalte(x, rolle, fuell, wert[, fehlt])"},
    {"slc_kal_ppy", slc_kal_ppy, METH_VARARGS, "slc_kal_ppy(day, zaehlt, regel) -> ppy"},
    {"slc_kal_fenster", slc_kal_fenster, METH_VARARGS, "slc_kal_fenster(day, modus, breite, lo)"},
    {"slc_kal_pfadtage", slc_kal_pfadtage, METH_VARARGS, "slc_kal_pfadtage(start, daten, day)"},
    {"slc_kal_termin", slc_kal_termin, METH_VARARGS, "slc_kal_termin(handel, n, k, rows, lag, eff)"},
    {"slc_kal_raster", slc_kal_raster, METH_VARARGS, "slc_kal_raster(day, X, k, zeile, XG, tage) -> G"},
    {"slc_kal_kalender", slc_kal_kalender, METH_VARARGS, "slc_kal_kalender(art, len, tage, lo, hi, out) -> Anzahl"},
    {"slc_kal_align_col", slc_kal_align_col, METH_VARARGS,
     "slc_kal_align_col(dates, fdates, fvals, rolle, fuell, von, bis, max_gap, out, filled) -> lange Luecken"},
    {"slc_kal_macro", slc_kal_macro, METH_VARARGS, "slc_kal_macro(md, v, periods, transform, avail, lag, unit, dates, out) -> periods"},
    {"slc_kal_splice", slc_kal_splice, METH_VARARGS, "slc_kal_splice(V, Fl, n, lv, src) -> erste Zeile"},
    {"slc_kal_umrechnen", slc_kal_umrechnen, METH_VARARGS, "slc_kal_umrechnen(x, f, modus, fb, out)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

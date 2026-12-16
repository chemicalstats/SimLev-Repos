/* python/src/_ext_kon.cpp -- Hüllen des Bereichs KON im Modul simlev._ext (Methodentabelle simlev_ext_kon_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_kon_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne
 * Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_kon_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_kon_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _pla_sensitivity.py, _kon_planning.py, _abh_dependence.py, _kon_data_prep.py, _kon_backcast.py und
// _por_scenarios.py)
// ---------------------------------------------------------------------------

namespace {

// kon_ls_summary(x, n, tol, out): Zusammenfassung von planning_lumpsum_vs_dca (op 40, .ls_summary): x = adv (n Werte),
// tol -> out 6
PyObject* py_kon_ls_summary(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, tol;
    if (!PyArg_ParseTuple(args, "OddO:kon_ls_summary", &ox, &n, &tol, &oout)) return nullptr;
    const double par[2] = {n, tol};
    return ext::rv_call("kon_ls_summary", 40, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_40(nx, x, 2, par, nout, out, nullptr);
    });
}

// kon_order_stable(x, out): order(x) (stabil, fehlende zuletzt; op 58 Art 12) -> out nx (1-basiert)
PyObject* py_kon_order_stable(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:kon_order_stable", &ox, &oout)) return nullptr;
    const double par[1] = {12};
    return ext::rv_call("kon_order_stable", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_12(nx, x, 1, par, nout, out);
    });
}

// kon_align_period(x, k, ns, ne, common, mit_start, mit_end, out): Zeitraum von series_align (op 59 Art 5): x =
// (Anfaenge (k), Enden (k), start (ns), end (ne)), common 0/1, mit_start 0/1, mit_end 0/1 -> out 2 (von, bis)
PyObject* py_kon_align_period(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double k, ns, ne, common, mit_start, mit_end;
    if (!PyArg_ParseTuple(args, "OddddddO:kon_align_period", &ox, &k, &ns, &ne, &common, &mit_start, &mit_end, &oout)) return nullptr;
    const double par[7] = {5, k, ns, ne, common, mit_start, mit_end};
    return ext::rv_call("kon_align_period", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_5(nx, x, 7, par, nout, out);
    });
}

// kon_deflate_ref(x, n, nb, out): Bezugszeile von series_deflate (op 59 Art 6): x = (Werte (n), Tage (n), Bezugstag
// (nb, 0 oder 1)) -> out 2 (erste Zeile mit Wert, Bezugszeile; 1-basiert)
PyObject* py_kon_deflate_ref(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, nb;
    if (!PyArg_ParseTuple(args, "OddO:kon_deflate_ref", &ox, &n, &nb, &oout)) return nullptr;
    const double par[3] = {6, n, nb};
    return ext::rv_call("kon_deflate_ref", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_6(nx, x, 3, par, nout, out);
    });
}

// kon_index_before(x, n, m, out): Preisindex vor seinem ersten Datum NA (op 59 Art 7): x = (Werte (n), Tage (n), Tage
// des Index (m)) -> out n + 2 (Werte, erster und letzter Tag des Index)
PyObject* py_kon_index_before(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, m;
    if (!PyArg_ParseTuple(args, "OddO:kon_index_before", &ox, &n, &m, &oout)) return nullptr;
    const double par[3] = {7, n, m};
    return ext::rv_call("kon_index_before", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_7(nx, x, 3, par, nout, out);
    });
}

// kon_share_true(x, schwelle, out): length(b) > 0 && mean(b) >= schwelle (op 59 Art 10): x = b (0/1) -> out 1 (1/0)
PyObject* py_kon_share_true(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double schwelle;
    if (!PyArg_ParseTuple(args, "OdO:kon_share_true", &ox, &schwelle, &oout)) return nullptr;
    const double par[2] = {10, schwelle};
    return ext::rv_call("kon_share_true", 59, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_da_10(nx, x, 2, par, nout, out);
    });
}

// kon_mul(x, n, out): a * b (op 63 Art 0): x = (a (n), b (n oder 1)) -> out n
PyObject* py_kon_mul(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:kon_mul", &ox, &n, &oout)) return nullptr;
    const double par[2] = {0, n};
    return ext::rv_call("kon_mul", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_0(nx, x, 2, par, nout, out);
    });
}

// kon_nonpos_na(x, out): Werte <= 0 als NA, NA/NaN bleiben (op 63 Art 1) -> out nx
PyObject* py_kon_nonpos_na(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:kon_nonpos_na", &ox, &oout)) return nullptr;
    const double par[1] = {1};
    return ext::rv_call("kon_nonpos_na", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_1(nx, x, 1, par, nout, out);
    });
}

// kon_r_squared(x, m, out): r_squared (op 63 Art 2): x = (Korrelation c), m -> out 1 (c * c bei m - 1 > 2, sonst NA)
PyObject* py_kon_r_squared(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m;
    if (!PyArg_ParseTuple(args, "OdO:kon_r_squared", &ox, &m, &oout)) return nullptr;
    const double par[2] = {2, m};
    return ext::rv_call("kon_r_squared", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_2(nx, x, 2, par, nout, out);
    });
}

// kon_drag_day(x, out): drag_per_day (op 63 Art 3): x = (drag) -> out 1 (drag / 100 / 365 * 100)
PyObject* py_kon_drag_day(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:kon_drag_day", &ox, &oout)) return nullptr;
    const double par[1] = {3};
    return ext::rv_call("kon_drag_day", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_3(nx, x, 1, par, nout, out);
    });
}

// kon_first_valid(x, out): erste Stelle mit Wert (op 63 Art 4) -> out 1 (1-basiert, 0 = keine)
PyObject* py_kon_first_valid(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:kon_first_valid", &ox, &oout)) return nullptr;
    const double par[1] = {4};
    return ext::rv_call("kon_first_valid", 63, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_bcsc_4(nx, x, 1, par, nout, out);
    });
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_kon_chk.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what, opt) hull_buf((o), (v), (w), 4, "il", (len), (what), (opt))
/* Zahl der Werte eines Puffers (nicht belegt: 0) */
#define NB(v) ((int64_t) ((v).itemsize ? (v).len / (v).itemsize : 0))

/* slc_series_dates(day, regel, row int32 | None, type int32, value, info) -> (nf, gap); ohne row nur zaehlen */
static PyObject *slc_series_dates(PyObject *self, PyObject *args)
{
    PyObject *d, *o[4];
    int regel, st, k;
    Py_buffer vd = {}, vo[4] = {};
    int64_t nf = 0;
    double gap = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOO", &d, &regel, &o[0], &o[1], &o[2], &o[3])) return NULL;
    if (DBUF(d, &vd, 0, -1, "day") < 0) return NULL;
    const int voll = o[0] != Py_None;
    if (voll)
        for (k = 0; k < 4; k++) {
            int r = k < 2 ? IBUF(o[k], &vo[k], 1, -1, "out", 0) : DBUF(o[k], &vo[k], 1, -1, "out");
            if (r < 0) { rel(&vd); while (k-- > 0) rel(&vo[k]); return NULL; }
        }
    ctx_init(&cx);
    st = sl_series_dates(&cx, vd.len / 8, (const double *) vd.buf, regel, &nf, NB(vo[0]),
                         voll ? (int32_t *) vo[0].buf : NULL, NB(vo[1]), voll ? (int *) vo[1].buf : NULL, NB(vo[2]),
                         voll ? (double *) vo[2].buf : NULL, NB(vo[3]), voll ? (double *) vo[3].buf : NULL, &gap);
    rel(&vd);
    for (k = 0; k < 4; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ld)", (long long) nf, gap);
}

/* slc_series_scan(v, handel int32 | None, jump, revert, stale, regel, row int32 | None, type int32, value, info, info2,
 * summ int64[7]) -> (nf, first, last, code, wo); ohne row nur zaehlen */
static PyObject *slc_series_scan(PyObject *self, PyObject *args)
{
    PyObject *v, *h, *o[5], *s;
    double jump, revert;
    long long stale;
    int regel, st, k, code = 0;
    int32_t first = 0, last = 0, wo = 0;
    int64_t nf = 0;
    Py_buffer vv = {}, vh = {}, vo[5] = {}, vs = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOddLiOOOOOO", &v, &h, &jump, &revert, &stale, &regel, &o[0], &o[1], &o[2], &o[3],
                          &o[4], &s))
        return NULL;
    if (DBUF(v, &vv, 0, -1, "v") < 0) return NULL;
    const Py_ssize_t n = vv.len / 8;
    if (IBUF(h, &vh, 0, n, "handel", 1) < 0) { rel(&vv); return NULL; }
    if (hull_buf(s, &vs, 1, 8, "lq", 7, "summ", 0) < 0) { rel(&vv); rel(&vh); return NULL; }
    const int voll = o[0] != Py_None;
    if (voll)
        for (k = 0; k < 5; k++) {
            int r = k < 2 ? IBUF(o[k], &vo[k], 1, -1, "out", 0) : DBUF(o[k], &vo[k], 1, -1, "out");
            if (r < 0) { rel(&vv); rel(&vh); rel(&vs); while (k-- > 0) rel(&vo[k]); return NULL; }
        }
    ctx_init(&cx);
    st = sl_series_scan(&cx, n, (const double *) vv.buf, NB(vh), h == Py_None ? NULL : (const int *) vh.buf, jump,
                        revert, (int64_t) stale, regel, &nf, NB(vo[0]), voll ? (int32_t *) vo[0].buf : NULL, NB(vo[1]),
                        voll ? (int *) vo[1].buf : NULL, NB(vo[2]), voll ? (double *) vo[2].buf : NULL, NB(vo[3]),
                        voll ? (double *) vo[3].buf : NULL, NB(vo[4]), voll ? (double *) vo[4].buf : NULL, NB(vs),
                        (int64_t *) vs.buf, &first, &last, &code, &wo);
    rel(&vv); rel(&vh); rel(&vs);
    for (k = 0; k < 5; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Liiii)", (long long) nf, (int) first, (int) last, code, (int) wo);
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef NB

#define PY_SSIZE_T_CLEAN

#include "core/slc_kon_idx.h"

extern "C" {

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

/* bis zu 8 Felder je Aufruf; alle am Ende freigeben */
typedef struct { Py_buffer b[8]; int k; } felder;

static void frei(felder *f) { int i; for (i = 0; i < f->k; i++) rel(&f->b[i]); f->k = 0; }

/* float64-Feld der Laenge len (-1: beliebig); opt: None erlaubt (dann NULL) */
static int feld(felder *f, PyObject *o, int w, Py_ssize_t len, int opt, const char *what, double **p)
{
    Py_buffer *v = &f->b[f->k];
    if (hull_buf(o, v, w, 8, "d", len, what, opt) < 0) { frei(f); return -1; }
    f->k++;
    *p = v->obj ? (double *) v->buf : NULL;
    return 0;
}

/* slc_idx_leverage(idx, day, rt, handel int32 | None, leverage, expense, spread, start, out) */
static PyObject *slc_idx_leverage(PyObject *self, PyObject *args)
{
    PyObject *idx, *day, *rt, *hd, *out;
    double L, ex, sp, start, *px, *pd, *pr, *po;
    const int *ph = NULL;
    int st;
    int64_t n, nh = 0;
    felder f;
    sl_ctx cx;
    (void) self;
    f.k = 0;
    if (!PyArg_ParseTuple(args, "OOOOddddO", &idx, &day, &rt, &hd, &L, &ex, &sp, &start, &out)) return NULL;
    if (feld(&f, idx, 0, -1, 0, "idx (float64)", &px) < 0) return NULL;
    n = N(f.b[0]);
    if (feld(&f, day, 0, n, 0, "day (float64)", &pd) < 0 || feld(&f, rt, 0, n, 0, "rt (float64)", &pr) < 0 ||
        feld(&f, out, 1, n, 0, "out (float64)", &po) < 0)
        return NULL;
    if (hd != Py_None) {
        Py_buffer *v = &f.b[f.k];
        if (hull_buf(hd, v, 0, 4, "i", n, "handel (int32)", 0) < 0) { frei(&f); return NULL; }
        f.k++;
        ph = (const int *) v->buf;
        nh = N(*v);
    }
    ctx_init(&cx);
    st = sl_idx_leverage(&cx, n, px, N(f.b[1]), pd, N(f.b[2]), pr, nh, ph, L, ex, sp, start, po);
    frei(&f);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}

#undef N

#define PY_SSIZE_T_CLEAN

#include "core/slc_kon_kal.h"

extern "C" {

#define N(v) ((int64_t) ((v).len / ((v).itemsize ? (v).itemsize : 1)))

static inline int fbuf(PyObject *o, Py_buffer *v, int w, const char *what)
{ return hull_buf(o, v, w, 8, "d", -1, what, 0); }

static PyObject *len_fehler(const char *what)
{
    PyErr_Format(PyExc_TypeError, "interner Fehler: %s hat die falsche Laenge", what);
    return NULL;
}

/* ── Datenaufbereitung (seit 1.7.0; simlev/_kon_data_prep.py) ── */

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
    st = sl_kal_align_col(&cx, N(bd), (const double *) bd.buf, N(bfd), (const double *) bfd.buf, N(bfv),
                          (const double *) bfv.buf, rolle, fuell, von, bis, mg, 1 /* seit 1.7.0: per Datum */,
                          (double *) bo.buf, (int *) bf.buf,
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
    st = sl_kal_macro(&cx, N(bm), (const double *) bm.buf, N(bv), (const double *) bv.buf, (int64_t) per, tf, N(ba),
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
    st = sl_kal_splice(&cx, (int64_t) n, nc, N(bV), (const double *) bV.buf, N(bF),
                       Fl == Py_None ? NULL : (const int *) bF.buf,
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
    st = sl_kal_umrechnen(&cx, N(bx), (const double *) bx.buf, N(bf), (const double *) bf.buf, modus, fb,
                          (double *) bo.buf);
    rel(&bx); rel(&bf); rel(&bo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef N

#define PY_SSIZE_T_CLEAN

#include "core/slc_gkx_ctx.h"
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
/* wie D/DW, dazu die Zahl der Werte des Puffers in *len */
#define DL(o, n, len, w) ((const double *) buf(&B, (o), 0, 'd', (n), (len), (w)))
#define DWL(o, n, len, w) ((double *) buf(&B, (o), 1, 'd', (n), (len), (w)))

/* ── GARCH ── */

/* ── GPD ── */

/* ── DCC ── */

/* ── Backcast ── */

/* Daten der Zielfunktion: x (None: Regression), c1, c2 (None erlaubt), sp, dr, pos (int32, 1-basiert), logp */
typedef struct {
    int64_t m, nobs; const double *x, *c1, *c2, *sp, *dr, *logp; const int32_t *pos;
    Py_ssize_t nx, nc2, nsp, ndr, nlogp;   /* Längen der übergebenen Felder (None: 0) */
} bc_in;

static int bc_get(bufs *Bp, PyObject *x, PyObject *c1, PyObject *c2, PyObject *sp, PyObject *dr, PyObject *pos,
                  PyObject *logp, bc_in *a)
{
#define B (*Bp)
    Py_ssize_t m, no;
    a->c1 = (const double *) buf(Bp, c1, 0, 'd', -1, &m, "c1"); if (!a->c1) return -1;
    a->m = (int64_t) m;
    a->nx = a->nc2 = 0;
    a->x = (x == Py_None) ? NULL : DL(x, m, &a->nx, "x"); if (x != Py_None && !a->x) return -1;
    a->c2 = (c2 == Py_None) ? NULL : DL(c2, m, &a->nc2, "c2"); if (c2 != Py_None && !a->c2) return -1;
    a->sp = DL(sp, m, &a->nsp, "sp"); if (!a->sp) return -1;
    a->dr = DL(dr, m, &a->ndr, "dr"); if (!a->dr) return -1;
    a->pos = (const int32_t *) buf(Bp, pos, 0, 'i', -1, &no, "pos"); if (!a->pos) return -1;
    a->nobs = (int64_t) no;
    a->logp = DL(logp, no, &a->nlogp, "logp"); if (!a->logp) return -1;
    return 0;
#undef B
}

/* (x, c1, c2, lev, sp, dr, pos, logp, objective, loss, horizon, hw, par, fit, grad) -> (f, g oder None) */
static PyObject *slc_backcast_obj(PyObject *self, PyObject *args)
{
    PyObject *x, *c1, *c2, *sp, *dr, *pos, *logp, *par, *fit, *gl;
    int obj, loss, hor, grad, st, k;
    Py_ssize_t nf, npar = 0;
    double lev, hw, f = 0.0, g[3] = {0.0, 0.0, 0.0};
    const double *pp;
    const int32_t *fp;
    bc_in a;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOdOOOOiiidOOp", &x, &c1, &c2, &lev, &sp, &dr, &pos, &logp, &obj, &loss, &hor, &hw,
                          &par, &fit, &grad)) return NULL;
    FAIL_IF(bc_get(&B, x, c1, c2, sp, dr, pos, logp, &a) < 0);
    pp = DL(par, 3, &npar, "par"); FAIL_IF(!pp);
    fp = (const int32_t *) buf(&B, fit, 0, 'i', -1, &nf, "fit"); FAIL_IF(!fp);
    if (nf > 3) { bufs_free(&B); PyErr_SetString(PyExc_ValueError, "interner Fehler: hoechstens 3 Parameter"); return NULL; }
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, a.m, a.nx, a.x, a.c1, a.nc2, a.c2, lev, a.nsp, a.sp, a.ndr, a.dr, a.nobs, a.pos, a.nlogp,
                         a.logp, obj, loss, hor, hw, 0, npar, pp, (int) nf, fp, &f, grad ? g : NULL, NULL, 0, NULL);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    if (!grad) return Py_BuildValue("(dO)", f, Py_None);
    gl = PyTuple_New(nf);
    if (!gl) return NULL;
    for (k = 0; k < nf; k++) PyTuple_SET_ITEM(gl, k, PyFloat_FromDouble(g[k]));
    return Py_BuildValue("(dN)", f, gl);
}

/* Problem (x, c1, c2, lev, sp, dr, pos, logp, objective, loss, horizon, hw) am Anfang der Argumente */
#define BC_PA(a) (a).m, (a).nx, (a).x, (a).c1, (a).nc2, (a).c2, lev, (a).nsp, (a).sp, (a).ndr, (a).dr, (a).nobs, \
    (a).pos, (a).nlogp, (a).logp, obj, loss, hor, hw, 0
#define BC_PARSE(fmt, ...) PyArg_ParseTuple(args, "OOOdOOOOiiid" fmt, &x, &c1, &c2, &lev, &sp, &dr, &pos, &logp, &obj, \
    &loss, &hor, &hw, __VA_ARGS__)

/* (Problem, par0, fit, lo, hi) -> (par, value, code, rand) */
static PyObject *slc_backcast_fit(PyObject *self, PyObject *args)
{
    PyObject *x, *c1, *c2, *sp, *dr, *pos, *logp, *par0, *fit, *lo, *hi, *pl;
    int obj, loss, hor, st, k, code = 0, rand = 0;
    Py_ssize_t nf, npar = 0, nlo = 0, nhi = 0;
    double lev, hw, v = 0.0, p[3] = {0.0, 0.0, 0.0};
    const double *pp, *lp, *hp;
    const int32_t *fp;
    bc_in a;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!BC_PARSE("OOOO", &par0, &fit, &lo, &hi)) return NULL;
    FAIL_IF(bc_get(&B, x, c1, c2, sp, dr, pos, logp, &a) < 0);
    pp = DL(par0, 3, &npar, "par0"); FAIL_IF(!pp);
    fp = (const int32_t *) buf(&B, fit, 0, 'i', -1, &nf, "fit"); FAIL_IF(!fp);
    if (nf < 1 || nf > 3) { bufs_free(&B); PyErr_SetString(PyExc_ValueError, "interner Fehler: 1 bis 3 Parameter"); return NULL; }
    lp = DL(lo, nf, &nlo, "lower"); FAIL_IF(!lp);
    hp = DL(hi, nf, &nhi, "upper"); FAIL_IF(!hp);
    ctx_init(&cx);
    st = sl_backcast_fit(&cx, BC_PA(a), npar, pp, (int) nf, fp, nlo, lp, nhi, hp, 0, NULL, p, &v, &code, &rand);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    pl = PyTuple_New(nf);
    if (!pl) return NULL;
    for (k = 0; k < nf; k++) PyTuple_SET_ITEM(pl, k, PyFloat_FromDouble(p[k]));
    return Py_BuildValue("(Ndii)", pl, v, code, rand);
}

/* (Problem, par, e_lvl, e_ret) -> value; Fehler in die Felder (nobs bzw. max(nobs - horizon, 0)) */
static PyObject *slc_backcast_err(PyObject *self, PyObject *args)
{
    PyObject *x, *c1, *c2, *sp, *dr, *pos, *logp, *par, *el, *er;
    int obj, loss, hor, st;
    double lev, hw, f = 0.0, *ev, *rv;
    const double *pp;
    Py_ssize_t npar = 0, nrv = 0;
    bc_in a;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!BC_PARSE("OOO", &par, &el, &er)) return NULL;
    FAIL_IF(bc_get(&B, x, c1, c2, sp, dr, pos, logp, &a) < 0);
    pp = DL(par, 3, &npar, "par"); FAIL_IF(!pp);
    ev = DW(el, a.nobs, "e_lvl"); FAIL_IF(!ev);
    rv = DWL(er, a.nobs > hor ? a.nobs - hor : 0, &nrv, "e_ret"); FAIL_IF(!rv);
    ctx_init(&cx);
    st = sl_backcast_obj(&cx, BC_PA(a), npar, pp, 0, NULL, &f, NULL, ev, nrv, rv);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(f);
}

/* (e, loss) -> value */
static PyObject *slc_backcast_loss(PyObject *self, PyObject *args)
{
    PyObject *eo;
    int loss, st;
    Py_ssize_t n;
    double v = 0.0;
    const double *e;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "Oi", &eo, &loss)) return NULL;
    e = (const double *) buf(&B, eo, 0, 'd', -1, &n, "e"); FAIL_IF(!e);
    ctx_init(&cx);
    st = sl_backcast_loss(&cx, n, e, loss, &v);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(v);
}

/* (Problem, par0, which, grid, metrics, vals) -> (best, vmin, mbest oder None, rand) */
static PyObject *slc_backcast_grid(PyObject *self, PyObject *args)
{
    PyObject *x, *c1, *c2, *sp, *dr, *pos, *logp, *par0, *grid, *vals, *mb;
    int obj, loss, hor, st, which, met, rand = 0, k;
    Py_ssize_t ng, npar = 0;
    int64_t ib = 0;
    int32_t m6[6];
    double lev, hw, vmin = 0.0, *vv;
    const double *pp, *g;
    bc_in a;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!BC_PARSE("OiOpO", &par0, &which, &grid, &met, &vals)) return NULL;
    FAIL_IF(bc_get(&B, x, c1, c2, sp, dr, pos, logp, &a) < 0);
    pp = DL(par0, 3, &npar, "par0"); FAIL_IF(!pp);
    g = (const double *) buf(&B, grid, 0, 'd', -1, &ng, "grid"); FAIL_IF(!g);
    vv = DW(vals, ng, "vals"); FAIL_IF(!vv);
    ctx_init(&cx);
    st = sl_backcast_grid(&cx, BC_PA(a), npar, pp, which, ng, g, met, vv, &ib, &vmin,
                          (int64_t) (sizeof m6 / sizeof m6[0]), m6, &rand);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    if (!met) return Py_BuildValue("(ndOi)", (Py_ssize_t) ib, vmin, Py_None, rand);
    mb = PyTuple_New(6);
    if (!mb) return NULL;
    for (k = 0; k < 6; k++) PyTuple_SET_ITEM(mb, k, PyLong_FromLong(m6[k]));
    return Py_BuildValue("(ndNi)", (Py_ssize_t) ib, vmin, mb, rand);
}

/* (Problem, par0, which, lo, hi, tol) -> (par, value, nbad, rand) */
static PyObject *slc_backcast_fit1(PyObject *self, PyObject *args)
{
    PyObject *x, *c1, *c2, *sp, *dr, *pos, *logp, *par0;
    int obj, loss, hor, st, which, rand = 0;
    int64_t nbad = 0;
    double lev, hw, lo, hi, tol, t = 0.0, v = 0.0;
    const double *pp;
    Py_ssize_t npar = 0;
    bc_in a;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!BC_PARSE("Oiddd", &par0, &which, &lo, &hi, &tol)) return NULL;
    FAIL_IF(bc_get(&B, x, c1, c2, sp, dr, pos, logp, &a) < 0);
    pp = DL(par0, 3, &npar, "par0"); FAIL_IF(!pp);
    ctx_init(&cx);
    st = sl_backcast_fit1(&cx, BC_PA(a), npar, pp, which, lo, hi, tol, &t, &v, &nbad, &rand);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(ddni)", t, v, (Py_ssize_t) nbad, rand);
}

/* (err (spaltenweise), n, G) -> Indizes (6) */
static PyObject *slc_backcast_metric_table(PyObject *self, PyObject *args)
{
    PyObject *eo, *t;
    Py_ssize_t n, G, ne = 0;
    int st, k;
    int32_t b[6];
    const double *e;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "Onn", &eo, &n, &G)) return NULL;
    e = DL(eo, n * G, &ne, "err"); FAIL_IF(!e);
    ctx_init(&cx);
    st = sl_backcast_metric_table(&cx, n, G, ne, e, (int64_t) (sizeof b / sizeof b[0]), b, 0, NULL);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    t = PyTuple_New(6);
    if (!t) return NULL;
    for (k = 0; k < 6; k++) PyTuple_SET_ITEM(t, k, PyLong_FromLong(b[k]));
    return t;
}

/* (r, pos, logp, day, out9, rel) -> flags */
static PyObject *slc_backcast_diag(PyObject *self, PyObject *args)
{
    PyObject *ro, *po, *lo, *dy, *oo, *rl;
    Py_ssize_t m, no, nlp = 0, nd = 0, nout = 0;
    int st, flags = 0;
    const double *r, *lp, *d;
    const int32_t *pp;
    double *out, *rel;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOO", &ro, &po, &lo, &dy, &oo, &rl)) return NULL;
    r = (const double *) buf(&B, ro, 0, 'd', -1, &m, "r"); FAIL_IF(!r);
    pp = (const int32_t *) buf(&B, po, 0, 'i', -1, &no, "pos"); FAIL_IF(!pp);
    lp = DL(lo, no, &nlp, "logp"); FAIL_IF(!lp);
    d = DL(dy, no, &nd, "day"); FAIL_IF(!d);
    out = DWL(oo, 9, &nout, "out"); FAIL_IF(!out);
    rel = DW(rl, no, "rel"); FAIL_IF(!rel);
    ctx_init(&cx);
    st = sl_backcast_diag(&cx, (int64_t) m, r, (int64_t) no, pp, nlp, lp, nd, d, nout, out, rel, &flags);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLong(flags);
}

/* (idx, day, ter, rate, lev, geometric, ter_basis, rate_basis, lag, x, dd, ter_cost, fin, sp_unit, dr_unit) */
static PyObject *slc_backcast_prep(PyObject *self, PyObject *args)
{
    PyObject *io, *dy, *to, *ra, *o[6];
    Py_ssize_t n, lag, nd = 0, nt = 0, nr = 0;
    int st, geom, k;
    double lev, tb, rb, *w[6];
    const double *idx, *day, *ter, *rate;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOdpddnOOOOOO", &io, &dy, &to, &ra, &lev, &geom, &tb, &rb, &lag, &o[0], &o[1], &o[2],
                          &o[3], &o[4], &o[5])) return NULL;
    idx = (const double *) buf(&B, io, 0, 'd', -1, &n, "idx"); FAIL_IF(!idx);
    day = DL(dy, n, &nd, "day"); FAIL_IF(!day);
    ter = DL(to, n, &nt, "ter"); FAIL_IF(!ter);
    rate = DL(ra, n, &nr, "rate"); FAIL_IF(!rate);
    for (k = 0; k < 6; k++) { w[k] = DW(o[k], n, "Ausgabe"); FAIL_IF(!w[k]); }
    ctx_init(&cx);
    st = sl_backcast_prep(&cx, n, idx, nd, day, nt, ter, nr, rate, lev, geom, tb, rb, lag, w[0], w[1], w[2], w[3], w[4],
                          w[5]);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* (modell, x, c1, c2, lev, ab, sp, dr, par, out); x, c1, c2, ab None erlaubt */
static PyObject *slc_backcast_mr(PyObject *self, PyObject *args)
{
    PyObject *xo, *c1o, *c2o, *abo, *spo, *dro, *pao, *oo;
    int modell, st;
    Py_ssize_t n, nx = 0, nc1 = 0, nc2 = 0, nab = 0, ndr = 0, npar = 0;
    double lev, *out;
    const double *x = NULL, *c1 = NULL, *c2 = NULL, *ab = NULL, *sp, *dr, *par;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "iOOOdOOOOO", &modell, &xo, &c1o, &c2o, &lev, &abo, &spo, &dro, &pao, &oo)) return NULL;
    sp = (const double *) buf(&B, spo, 0, 'd', -1, &n, "sp"); FAIL_IF(!sp);
    dr = DL(dro, n, &ndr, "dr"); FAIL_IF(!dr);
    if (xo != Py_None) { x = DL(xo, n, &nx, "x"); FAIL_IF(!x); }
    if (c1o != Py_None) { c1 = DL(c1o, n, &nc1, "c1"); FAIL_IF(!c1); }
    if (c2o != Py_None) { c2 = DL(c2o, n, &nc2, "c2"); FAIL_IF(!c2); }
    if (abo != Py_None) { ab = DL(abo, 2, &nab, "ab"); FAIL_IF(!ab); }
    par = DL(pao, 3, &npar, "par"); FAIL_IF(!par);
    out = DW(oo, n, "r"); FAIL_IF(!out);
    ctx_init(&cx);
    st = sl_backcast_mr(&cx, n, modell, nx, x, nc1, c1, nc2, c2, lev, nab, ab, sp, ndr, dr, npar, par, out);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* (x, prod, lev, cors) -> (sd0, lag, code) */
static PyObject *slc_backcast_lag(PyObject *self, PyObject *args)
{
    PyObject *xo, *po, *co, *t;
    Py_ssize_t n, np_ = 0, nco = 0;
    int st, lag = 0, code = 0, sd0[5], k;
    double lev, *cors;
    const double *x, *prod;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOdO", &xo, &po, &lev, &co)) return NULL;
    x = (const double *) buf(&B, xo, 0, 'd', -1, &n, "x"); FAIL_IF(!x);
    prod = DL(po, n, &np_, "prod"); FAIL_IF(!prod);
    cors = DWL(co, 5, &nco, "cors"); FAIL_IF(!cors);
    ctx_init(&cx);
    st = sl_backcast_lag(&cx, n, x, np_, prod, lev, nco, cors, (int64_t) (sizeof sd0 / sizeof sd0[0]), sd0, &lag,
                         &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    t = PyTuple_New(5);
    if (!t) return NULL;
    for (k = 0; k < 5; k++) PyTuple_SET_ITEM(t, k, PyLong_FromLong(sd0[k]));
    return Py_BuildValue("(Nii)", t, lag, code);
}

/* (prod, idx, day, start, end, lo, hi, pos (int32, n), logp (n)) -> (w0, w1, nobs, code) */
static PyObject *slc_backcast_window(PyObject *self, PyObject *args)
{
    PyObject *po, *io, *dy, *pso, *lpo;
    Py_ssize_t n, lo, hi, ni = 0, nd = 0, nps = 0, nlp = 0;
    int st, code = 0;
    int64_t w0 = 0, w1 = 0, no = 0;
    double start, end, *lp;
    int32_t *ps;
    const double *prod, *idx, *day;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOddnnOO", &po, &io, &dy, &start, &end, &lo, &hi, &pso, &lpo)) return NULL;
    prod = (const double *) buf(&B, po, 0, 'd', -1, &n, "prod"); FAIL_IF(!prod);
    idx = DL(io, n, &ni, "idx"); FAIL_IF(!idx);
    day = DL(dy, n, &nd, "day"); FAIL_IF(!day);
    ps = (int32_t *) buf(&B, pso, 1, 'i', n, &nps, "pos"); FAIL_IF(!ps);
    lp = DWL(lpo, n, &nlp, "logp"); FAIL_IF(!lp);
    ctx_init(&cx);
    st = sl_backcast_window(&cx, n, prod, ni, idx, nd, day, start, end, 0, NULL, lo, hi, &w0, &w1, nps, ps, nlp, lp,
                            &no, &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(nnni)", (Py_ssize_t) w0, (Py_ssize_t) w1, (Py_ssize_t) no, code);
}

/* (prod, x, pos, lo, y, xx) -> nok */
static PyObject *slc_backcast_regpairs(PyObject *self, PyObject *args)
{
    PyObject *po, *xo, *ddo, *pso, *yo, *xxo, *dzo;
    Py_ssize_t n, no, lo, nx = 0, ndd = 0;
    int st;
    int64_t k = 0;
    double *y, *xx, *dz;
    const double *prod, *x, *dd;
    const int32_t *ps;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOnOOO", &po, &xo, &ddo, &pso, &lo, &yo, &xxo, &dzo)) return NULL;
    prod = (const double *) buf(&B, po, 0, 'd', -1, &n, "prod"); FAIL_IF(!prod);
    x = DL(xo, n, &nx, "x"); FAIL_IF(!x);
    dd = DL(ddo, n, &ndd, "dd"); FAIL_IF(!dd);
    ps = (const int32_t *) buf(&B, pso, 0, 'i', -1, &no, "pos"); FAIL_IF(!ps);
    y = DW(yo, no, "y"); FAIL_IF(!y);
    xx = DW(xxo, no, "xx"); FAIL_IF(!xx);
    dz = DW(dzo, no, "dd_out"); FAIL_IF(!dz);
    ctx_init(&cx);
    st = sl_backcast_regpairs(&cx, n, prod, nx, x, ndd, dd, no, ps, lo, y, xx, dz, &k);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromSsize_t((Py_ssize_t) k);
}

/* (modell, lev, fit int32) -> (fit, codes) */
static PyObject *slc_backcast_fitset(PyObject *self, PyObject *args)
{
    PyObject *fo, *a, *b;
    Py_ssize_t nf;
    int modell, st, no = 0, nc = 0, codes[3], k;
    int32_t o[3];
    double lev;
    const int32_t *f;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "idO", &modell, &lev, &fo)) return NULL;
    f = (const int32_t *) buf(&B, fo, 0, 'i', -1, &nf, "fit"); FAIL_IF(!f);
    if (nf > 3) { bufs_free(&B); PyErr_SetString(PyExc_ValueError, "interner Fehler: hoechstens 3 Parameter"); return NULL; }
    ctx_init(&cx);
    st = sl_backcast_fitset(&cx, 0, modell, lev, (int) nf, f, (int64_t) (sizeof o / sizeof o[0]), o, &no,
                            (int64_t) (sizeof codes / sizeof codes[0]), codes, &nc);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    a = PyTuple_New(no); b = PyTuple_New(nc);
    if (!a || !b) { Py_XDECREF(a); Py_XDECREF(b); return NULL; }
    for (k = 0; k < no; k++) PyTuple_SET_ITEM(a, k, PyLong_FromLong(o[k]));
    for (k = 0; k < nc; k++) PyTuple_SET_ITEM(b, k, PyLong_FromLong(codes[k]));
    return Py_BuildValue("(NN)", a, b);
}

/* (prod, day, modus, sday) -> (k0, last_obs, code) */
static PyObject *slc_backcast_k0(PyObject *self, PyObject *args)
{
    PyObject *po, *dy;
    Py_ssize_t n, nd = 0;
    int modus, st, code = 0;
    int64_t k0 = 0, last = 0;
    double sday;
    const double *prod, *day;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOid", &po, &dy, &modus, &sday)) return NULL;
    prod = (const double *) buf(&B, po, 0, 'd', -1, &n, "prod"); FAIL_IF(!prod);
    day = DL(dy, n, &nd, "day"); FAIL_IF(!day);
    ctx_init(&cx);
    st = sl_backcast_k0(&cx, n, prod, nd, day, modus, sday, &k0, &last, &code);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(nni)", (Py_ssize_t) k0, (Py_ssize_t) last, code);
}

/* (prod, idx, r_mod, k0, fill, rebase, value, ret, model, source (int32)) -> (last_obs, f0) */
static PyObject *slc_backcast_chain(PyObject *self, PyObject *args)
{
    PyObject *po, *io, *ro, *ho, *eo, *vo, *rto, *mo, *so;
    Py_ssize_t m, n, k0, ni = 0, nrm = 0, nrs = 0;
    int fill, st;
    int64_t last = 0, f0 = 0;
    double rebase, *v, *rt, *md;
    int32_t *src;
    const int32_t *hd = NULL;
    const double *prod, *idx, *rm, *rs = NULL;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOnidOOOO", &po, &io, &ro, &ho, &eo, &k0, &fill, &rebase, &vo, &rto, &mo, &so)) return NULL;
    prod = (const double *) buf(&B, po, 0, 'd', -1, &m, "prod"); FAIL_IF(!prod);
    idx = DL(io, m, &ni, "idx"); FAIL_IF(!idx);
    rm = DL(ro, m, &nrm, "r_mod"); FAIL_IF(!rm);
    if (eo != Py_None) { rs = DL(eo, m, &nrs, "resid"); FAIL_IF(!rs); }
    n = m;
    if (ho != Py_None) { hd = (const int32_t *) buf(&B, ho, 0, 'i', -1, &n, "handel"); FAIL_IF(!hd); }
    v = DW(vo, n, "value"); FAIL_IF(!v);
    rt = DW(rto, n, "ret"); FAIL_IF(!rt);
    md = DW(mo, n, "model"); FAIL_IF(!md);
    src = IW(so, n, "source"); FAIL_IF(!src);
    ctx_init(&cx);
    st = sl_backcast_chain(&cx, n, m, prod, ni, idx, nrm, rm, (const int *) hd, nrs, rs, k0, fill, rebase, v, rt, md,
                           (int *) src, &last, &f0);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(nn)", (Py_ssize_t) last, (Py_ssize_t) f0);
}

/* Reststreuung (seit 1.7.0): (prod, r_mod, lo, hi, k0, draws int32 oder None, out oder None) -> (pool_n, back_n) */
static PyObject *slc_backcast_resid(PyObject *self, PyObject *args)
{
    PyObject *po, *ro, *dro, *oo;
    Py_ssize_t n, nd = 0, lo, hi, k0, nrm = 0;
    int st;
    int64_t np = 0, nb = 0;
    const double *prod, *rm;
    const int32_t *dr = NULL;
    double *out = NULL;
    bufs B = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOnnnOO", &po, &ro, &lo, &hi, &k0, &dro, &oo)) return NULL;
    prod = (const double *) buf(&B, po, 0, 'd', -1, &n, "prod"); FAIL_IF(!prod);
    rm = DL(ro, n, &nrm, "r_mod"); FAIL_IF(!rm);
    if (dro != Py_None) {
        dr = (const int32_t *) buf(&B, dro, 0, 'i', -1, &nd, "draws"); FAIL_IF(!dr);
        out = DW(oo, n, "out"); FAIL_IF(!out);
    }
    ctx_init(&cx);
    st = sl_backcast_resid(&cx, n, prod, nrm, rm, lo, hi, k0, nd, dr, &np, &nb, out);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(nn)", (Py_ssize_t) np, (Py_ssize_t) nb);
}

/* ── MS-GARCH, HMM ── */

/* ── Bootstrap-Kerne: erstes Argument der Zustand (32 Byte), Ausgaben vom Aufrufer ── */

#define BOOT_DONE(st)                                                    \
    do {                                                                 \
        if ((st) == SL_OK) memcpy(sdst, r.s, 32);                        \
        bufs_free(&B);                                                   \
        if (finish(&cx, (st)) < 0) return NULL;                          \
        Py_RETURN_NONE;                                                  \
    } while (0)

/* ── ohne Zufall ── */

}  /* extern "C" */

#undef D
#undef DW
#undef I
#undef IW
#undef FAIL_IF
#undef B
#undef BC_PA
#undef BC_PARSE
#undef BOOT_DONE

extern "C" {

PyMethodDef simlev_ext_kon_methods[] = {
    {"slc_series_dates", slc_series_dates, METH_VARARGS, "slc_series_dates(day, regel, row, type, value, info) -> (nf, gap)"},
    {"slc_series_scan", slc_series_scan, METH_VARARGS, "slc_series_scan(v, handel, jump, revert, stale, regel, row, type, value, info, info2, summ) -> (nf, first, last, code, wo)"},
    {"slc_idx_leverage", slc_idx_leverage, METH_VARARGS,
     "slc_idx_leverage(idx, day, rt, handel, leverage, expense, spread, start, out)"},
    {"slc_kal_align_col", slc_kal_align_col, METH_VARARGS,
     "slc_kal_align_col(dates, fdates, fvals, rolle, fuell, von, bis, max_gap, out, filled) -> lange Luecken"},
    {"slc_kal_macro", slc_kal_macro, METH_VARARGS, "slc_kal_macro(md, v, periods, transform, avail, lag, unit, dates, out) -> periods"},
    {"slc_kal_splice", slc_kal_splice, METH_VARARGS, "slc_kal_splice(V, Fl, n, lv, src) -> erste Zeile"},
    {"slc_kal_umrechnen", slc_kal_umrechnen, METH_VARARGS, "slc_kal_umrechnen(x, f, modus, fb, out)"},
    {"slc_backcast_obj", slc_backcast_obj, METH_VARARGS, "Zielfunktion von backcast_fit"},
    {"slc_backcast_fit", slc_backcast_fit, METH_VARARGS, "Fit mehrerer Parameter von backcast_fit"},
    {"slc_backcast_err", slc_backcast_err, METH_VARARGS, "Zielfunktion von backcast_fit mit Fehlervektoren"},
    {"slc_backcast_loss", slc_backcast_loss, METH_VARARGS, "Verlust von backcast_fit"},
    {"slc_backcast_grid", slc_backcast_grid, METH_VARARGS, "Gittersuche von backcast_fit"},
    {"slc_backcast_fit1", slc_backcast_fit1, METH_VARARGS, "Brent-Suche von backcast_fit"},
    {"slc_backcast_metric_table", slc_backcast_metric_table, METH_VARARGS, "Kennzahlen des Gitters"},
    {"slc_backcast_diag", slc_backcast_diag, METH_VARARGS, "Diagnosen der Rückrechnung"},
    {"slc_backcast_prep", slc_backcast_prep, METH_VARARGS, "Vorbereitung der Rückrechnung"},
    {"slc_backcast_mr", slc_backcast_mr, METH_VARARGS, "Modellrenditen der Rückrechnung"},
    {"slc_backcast_lag", slc_backcast_lag, METH_VARARGS, "Lag-Suche der Rückrechnung"},
    {"slc_backcast_window", slc_backcast_window, METH_VARARGS, "Fit-Fenster der Rückrechnung"},
    {"slc_backcast_regpairs", slc_backcast_regpairs, METH_VARARGS, "Regressionspaare der Rückrechnung"},
    {"slc_backcast_fitset", slc_backcast_fitset, METH_VARARGS, "gefittete Parameter der Rückrechnung"},
    {"slc_backcast_k0", slc_backcast_k0, METH_VARARGS, "Verkettungszeile"},
    {"slc_backcast_chain", slc_backcast_chain, METH_VARARGS, "Verkettung der Rückrechnung"},
    {"slc_backcast_resid", slc_backcast_resid, METH_VARARGS, "Reststreuung der Rückrechnung"},
    {"kon_ls_summary", py_kon_ls_summary, METH_VARARGS, "kon_ls_summary(x, n, tol, out): op 40"},
    {"kon_order_stable", py_kon_order_stable, METH_VARARGS, "kon_order_stable(x, out): op 58 Art 12"},
    {"kon_align_period", py_kon_align_period, METH_VARARGS, "kon_align_period(x, k, ns, ne, common, mit_start, mit_end, out): op 59 Art 5"},
    {"kon_deflate_ref", py_kon_deflate_ref, METH_VARARGS, "kon_deflate_ref(x, n, nb, out): op 59 Art 6"},
    {"kon_index_before", py_kon_index_before, METH_VARARGS, "kon_index_before(x, n, m, out): op 59 Art 7"},
    {"kon_share_true", py_kon_share_true, METH_VARARGS, "kon_share_true(x, schwelle, out): op 59 Art 10"},
    {"kon_mul", py_kon_mul, METH_VARARGS, "kon_mul(x, n, out): op 63 Art 0"},
    {"kon_nonpos_na", py_kon_nonpos_na, METH_VARARGS, "kon_nonpos_na(x, out): op 63 Art 1"},
    {"kon_r_squared", py_kon_r_squared, METH_VARARGS, "kon_r_squared(x, m, out): op 63 Art 2"},
    {"kon_drag_day", py_kon_drag_day, METH_VARARGS, "kon_drag_day(x, out): op 63 Art 3"},
    {"kon_first_valid", py_kon_first_valid, METH_VARARGS, "kon_first_valid(x, out): op 63 Art 4"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

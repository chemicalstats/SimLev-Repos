/* python/src/_ext_gre.cpp -- Hüllen des Bereichs GRE im Modul simlev._ext (Methodentabelle simlev_ext_gre_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "core/slc_gre_ret.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "i", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }

/* slc_ret_dep(day, unit, handel bool (n) | None, X (n na), na, Z (n nz) | None, nz, drop_flat, regel, rows int64 (n),
 * R (n na), Zo (n nz)[, gap int64 (na) | None[, grenze bool (n) | None]]) -> (nr, code); unit 0 Tag, 1 Woche, 2 Monat;
 * grenze seit 1.7.0: Zeilen, an denen ein neuer Abschnitt beginnt (Episoden von regime_subset) */
static PyObject *slc_ret_dep(PyObject *self, PyObject *args)
{
    PyObject *o[4], *out[3];
    long long na, nz;
    int unit, drop_flat, regel, st, code = 0;
    int64_t nr = 0;
    int *hd = NULL;
    Py_buffer b[7] = {};
    sl_ctx cx;
    (void) self;
    PyObject *og = Py_None, *ogr = Py_None;
    if (!PyArg_ParseTuple(args, "OiOOLOLpiOOO|OO", &o[0], &unit, &o[1], &o[2], &na, &o[3], &nz, &drop_flat, &regel,
                          &out[0], &out[1], &out[2], &og, &ogr)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8, cap = n > 0 ? n : 1;
    int r = 0;
    if (o[1] != Py_None) r = BBUF(o[1], &b[1], 0, n, "handel");
    if (r == 0) r = DBUF(o[2], &b[2], 0, (Py_ssize_t) (n * na), "X");
    if (r == 0 && o[3] != Py_None) r = DBUF(o[3], &b[3], 0, (Py_ssize_t) (n * nz), "Z");
    if (r == 0) r = LBUF(out[0], &b[4], 1, cap, "rows");
    if (r == 0) r = DBUF(out[1], &b[5], 1, (Py_ssize_t) (cap * (na > 0 ? na : 1)), "R");
    if (r == 0) r = DBUF(out[2], &b[6], 1, (Py_ssize_t) (cap * (nz > 0 ? nz : 1)), "Zo");
    if (r < 0) { rel_n(b, 7); return NULL; }
    Py_buffer bg = {};
    int64_t *gp = NULL;   /* seit 1.7.0: gap int64 (na), Perioden ohne eigenen Kurs je Anlage */
    if (og != Py_None) {
        if (LBUF(og, &bg, 1, (Py_ssize_t) na, "gap") < 0) { rel_n(b, 7); return NULL; }
        gp = (int64_t *) bg.buf;
    }
    Py_buffer bgr = {};
    if (ogr != Py_None && BBUF(ogr, &bgr, 0, n, "grenze") < 0) { rel_n(b, 7); rel(&bg); return NULL; }
    if (o[1] != Py_None) {
        hd = (int *) malloc((size_t) cap * sizeof(int));
        if (!hd) { rel_n(b, 7); rel(&bg); rel(&bgr); return PyErr_NoMemory(); }
        for (Py_ssize_t i = 0; i < n; i++) hd[i] = ((const unsigned char *) b[1].buf)[i] != 0;
    }
    ctx_init(&cx);
    st = sl_ret_dep(&cx, n, (const double *) b[0].buf, unit, hd ? (int64_t) b[1].len : 0, hd, na, b[2].len / 8,
                    (const double *) b[2].buf, nz, o[3] != Py_None ? b[3].len / 8 : 0,
                    o[3] != Py_None ? (const double *) b[3].buf : NULL, NULL, ogr != Py_None ? (int64_t) bgr.len : 0,
                    ogr != Py_None ? (const unsigned char *) bgr.buf : NULL, drop_flat, regel, &nr,
                    (int64_t *) b[4].buf, b[5].len / 8, (double *) b[5].buf, b[6].len / 8, (double *) b[6].buf, gp,
                    &code);
    free(hd);
    rel_n(b, 7);
    rel(&bg); rel(&bgr);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) nr, code);
}

/* Handelstage (bool n) oder None -> int-Feld (malloc) bzw. NULL; *fehler bei Speichermangel */
static int *handel_von(PyObject *o, Py_buffer *b, Py_ssize_t n, int *fehler)
{
    *fehler = 0;
    if (o == Py_None) return NULL;
    int *hd = (int *) malloc((size_t) (n > 0 ? n : 1) * sizeof(int));
    if (!hd) { *fehler = 1; return NULL; }
    for (Py_ssize_t i = 0; i < n; i++) hd[i] = ((const unsigned char *) b->buf)[i] != 0;
    return hd;
}

/* slc_ret_paar(b, a, art, out[, bruch bool | None]) -> None: out[i] = Rendite(b[i], a[i]) der Art art (SL_RET_*);
 * bruch (seit 1.7.0, Länge teilt n, wiederholt: je Zeile einer spaltenweisen Matrix): Paar über eine Abschnittsgrenze
 * -> NA (sl_ret_quot regel 1) */
static PyObject *slc_ret_paar(PyObject *self, PyObject *args)
{
    PyObject *o[3], *obr = Py_None;
    int art, st;
    Py_buffer b[3] = {}, bbr = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiO|O", &o[0], &o[1], &art, &o[2], &obr)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "b") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = DBUF(o[1], &b[1], 0, n, "a");
    if (r == 0) r = DBUF(o[2], &b[2], 1, n, "out");
    if (r == 0 && obr != Py_None) r = BBUF(obr, &bbr, 0, -1, "bruch");
    if (r < 0) { rel_n(b, 3); rel(&bbr); return NULL; }
    unsigned char *br = NULL;
    if (obr != Py_None) {
        const Py_ssize_t nb = bbr.len;
        if (nb < 1 || (n % nb) != 0) {
            rel_n(b, 3); rel(&bbr);
            PyErr_SetString(PyExc_TypeError, "interner Fehler: ret_paar: bruch");
            return NULL;
        }
        br = (unsigned char *) malloc((size_t) (n > 0 ? n : 1));
        if (!br) { rel_n(b, 3); rel(&bbr); return PyErr_NoMemory(); }
        for (Py_ssize_t i = 0; i < n; i++) br[i] = ((const unsigned char *) bbr.buf)[i % nb] != 0;
    }
    ctx_init(&cx);
    st = sl_ret_quot(&cx, n, b[0].len / 8, (const double *) b[0].buf, 1, b[1].len / 8, (const double *) b[1].buf, 1,
                     art, br ? (int64_t) n : 0, br, br ? 1 : 0, (double *) b[2].buf, NULL);
    free(br);
    rel_n(b, 3); rel(&bbr);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ret_opt(day, unit, handel bool (n) | None, X (n na), na, lo, hi, fenster, drop_partial, R (Platz), rows int64
 * (Platz)[, grenze bool (n) | None]) -> (nr, ppy, partial, code, bad_col); lo, hi 1-basiert; grenze wie slc_ret_dep */
static PyObject *slc_ret_opt(PyObject *self, PyObject *args)
{
    PyObject *o[3], *out[2];
    long long na, lo, hi;
    int unit, fenster, dp, st, code = 0, partial = 0, fehler;
    int64_t nr = 0, bc = 0;
    double ppy = 0;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    PyObject *ogr = Py_None;
    Py_buffer bgr = {};
    if (!PyArg_ParseTuple(args, "OiOOLLLppOO|O", &o[0], &unit, &o[1], &o[2], &na, &lo, &hi, &fenster, &dp, &out[0],
                          &out[1], &ogr)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = 0;
    if (o[1] != Py_None) r = BBUF(o[1], &b[1], 0, n, "handel");
    if (r == 0) r = DBUF(o[2], &b[2], 0, (Py_ssize_t) (n * na), "X");
    if (r == 0) r = DBUF(out[0], &b[3], 1, -1, "R");
    if (r == 0) r = LBUF(out[1], &b[4], 1, -1, "rows");
    if (r == 0 && ogr != Py_None) r = BBUF(ogr, &bgr, 0, n, "grenze");
    if (r < 0) { rel_n(b, 5); rel(&bgr); return NULL; }
    const Py_ssize_t cap = (n && hi >= lo) ? hi - lo + 2 : 1;
    if (b[4].len / 8 < cap || b[3].len / 8 < cap * (na > 0 ? na : 1)) {
        rel_n(b, 5); rel(&bgr);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: ret_opt: Platz");
        return NULL;
    }
    int *hd = handel_von(o[1], &b[1], n, &fehler);
    if (fehler) { rel_n(b, 5); rel(&bgr); return PyErr_NoMemory(); }
    ctx_init(&cx);
    st = sl_ret_opt(&cx, n, (const double *) b[0].buf, unit, hd ? (int64_t) b[1].len : 0, hd, na, b[2].len / 8,
                    (const double *) b[2].buf, lo, hi, fenster, dp, ogr != Py_None ? (int64_t) bgr.len : 0,
                    ogr != Py_None ? (const unsigned char *) bgr.buf : NULL, 1 /* seit 1.7.0 Lueckenregel */, &nr,
                    b[3].len / 8, (double *) b[3].buf, b[4].len / 8, (int64_t *) b[4].buf, &ppy, &partial, &code, &bc);
    free(hd);
    rel_n(b, 5); rel(&bgr);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Ldiil)", (long long) nr, ppy, partial, code, (long) bc);
}

/* slc_ret_roll_lo(day, unit, handel bool (n) | None, rows int64, periods, lo int64) -> None (lo 1-basiert, 0 = keins) */
static PyObject *slc_ret_roll_lo(PyObject *self, PyObject *args)
{
    PyObject *o[4];
    int unit, st, fehler;
    long long periods;
    Py_buffer b[4] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOLO", &o[0], &unit, &o[1], &o[2], &periods, &o[3])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = 0;
    if (o[1] != Py_None) r = BBUF(o[1], &b[1], 0, n, "handel");
    if (r == 0) r = LBUF(o[2], &b[2], 0, -1, "rows");
    if (r == 0) r = LBUF(o[3], &b[3], 1, b[2].len / 8, "lo");
    if (r < 0) { rel_n(b, 4); return NULL; }
    int *hd = handel_von(o[1], &b[1], n, &fehler);
    if (fehler) { rel_n(b, 4); return PyErr_NoMemory(); }
    ctx_init(&cx);
    st = sl_ret_roll_lo(&cx, n, (const double *) b[0].buf, unit, hd ? (int64_t) b[1].len : 0, hd, b[2].len / 8,
                        (const int64_t *) b[2].buf, periods, (int64_t *) b[3].buf);
    free(hd);
    rel_n(b, 4);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ret_period_gross(day, unit, X (n nc), nc, end int64 (n), G (n nc)[, luecke int64 (nc) | None[, grenze bool (n) |
 * None]]) -> (ne, nrow, code, bad_col, bad_row, gap_n, gap_first); unit 2 Monat, 3 Quartal, 4 Jahr; grenze wie
 * slc_ret_dep */
static PyObject *slc_ret_period_gross(PyObject *self, PyObject *args)
{
    PyObject *o[4];
    long long nc;
    int unit, st, code = 0;
    int64_t ne = 0, nrow = 0, bc = 0, br = 0, gn = 0, gf = 0;
    Py_buffer b[4] = {};
    sl_ctx cx;
    (void) self;
    PyObject *ol = Py_None, *ogr = Py_None;
    if (!PyArg_ParseTuple(args, "OiOLOO|OO", &o[0], &unit, &o[1], &nc, &o[2], &o[3], &ol, &ogr)) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8, cap = n > 0 ? n : 1;
    int r = DBUF(o[1], &b[1], 0, (Py_ssize_t) (n * nc), "X");
    if (r == 0) r = LBUF(o[2], &b[2], 1, cap, "end");
    if (r == 0) r = DBUF(o[3], &b[3], 1, (Py_ssize_t) (cap * (nc > 0 ? nc : 1)), "G");
    if (r < 0) { rel_n(b, 4); return NULL; }
    Py_buffer bl = {};
    int64_t *lk = NULL;   /* seit 1.7.0: luecke int64 (nc), Perioden ohne eigenen Kurs je Spalte */
    if (ol != Py_None) {
        if (LBUF(ol, &bl, 1, (Py_ssize_t) nc, "luecke") < 0) { rel_n(b, 4); return NULL; }
        lk = (int64_t *) bl.buf;
    }
    Py_buffer bgr = {};
    if (ogr != Py_None && BBUF(ogr, &bgr, 0, n, "grenze") < 0) { rel_n(b, 4); rel(&bl); return NULL; }
    ctx_init(&cx);
    /* seit 1.7.0 Regel 1 (Lueckenregel) */
    st = sl_ret_period_gross(&cx, n, (const double *) b[0].buf, unit, nc, b[1].len / 8, (const double *) b[1].buf,
                             ogr != Py_None ? (int64_t) bgr.len : 0,
                             ogr != Py_None ? (const unsigned char *) bgr.buf : NULL, 1, (int64_t *) b[2].buf, &ne,
                             b[3].len / 8, (double *) b[3].buf, &nrow, &code, &bc, &br, &gn, &gf, lk);
    rel_n(b, 4);
    rel(&bl); rel(&bgr);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LLiLLLL)", (long long) ne, (long long) nrow, code, (long long) bc, (long long) br,
                         (long long) gn, (long long) gf);
}

/* slc_ret_portfolio(G (nr nall), nr, nall, len int64 (ncand), col int32, w, M (nr ncand)) -> None */
static PyObject *slc_ret_portfolio(PyObject *self, PyObject *args)
{
    PyObject *o[5];
    long long nr, nall;
    int st;
    Py_buffer b[5] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLLOOOO", &o[0], &nr, &nall, &o[1], &o[2], &o[3], &o[4])) return NULL;
    int r = DBUF(o[0], &b[0], 0, (Py_ssize_t) (nr * nall), "G");
    if (r == 0) r = LBUF(o[1], &b[1], 0, -1, "len");
    if (r == 0) r = IBUF(o[2], &b[2], 0, -1, "col");
    if (r == 0) r = DBUF(o[3], &b[3], 0, b[2].len / 4, "w");
    if (r == 0) r = DBUF(o[4], &b[4], 1, (Py_ssize_t) (nr * (b[1].len / 8)), "M");
    if (r < 0) { rel_n(b, 5); return NULL; }
    const Py_ssize_t ncand = b[1].len / 8;
    int64_t tot = 0;
    for (Py_ssize_t j = 0; j < ncand; j++) tot += ((const int64_t *) b[1].buf)[j];
    if (tot != b[2].len / 4) {
        rel_n(b, 5);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: ret_portfolio: Laengen");
        return NULL;
    }
    ctx_init(&cx);
    st = sl_ret_portfolio(&cx, nr, nall, b[0].len / 8, (const double *) b[0].buf, ncand, (const int64_t *) b[1].buf,
                          b[2].len / 4, (const int *) b[2].buf, b[3].len / 8, (const double *) b[3].buf, b[4].len / 8,
                          (double *) b[4].buf);
    rel_n(b, 5);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ret_target(g (an Ort und Stelle), target, ppy[, len int64 | None, cw | None]) -> None; len None: regel 0
 * (Mittel aller Zeilen), sonst regel 1 (Zeilen je Land, Ländergewichte oder None = gleich) */
static PyObject *slc_ret_target(PyObject *self, PyObject *args)
{
    PyObject *o, *ol = Py_None, *ow = Py_None;
    double target, ppy;
    int st;
    Py_buffer b = {}, bl = {}, bw = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "Odd|OO", &o, &target, &ppy, &ol, &ow)) return NULL;
    if (DBUF(o, &b, 1, -1, "g") < 0) return NULL;
    if (ol != Py_None && LBUF(ol, &bl, 0, -1, "len") < 0) { rel(&b); return NULL; }
    const int64_t nl = ol != Py_None ? (int64_t) (bl.len / 8) : 0;
    if (ow != Py_None && DBUF(ow, &bw, 0, (Py_ssize_t) nl, "cw") < 0) { rel(&b); rel(&bl); return NULL; }
    ctx_init(&cx);
    st = sl_ret_target(&cx, b.len / 8, (double *) b.buf, target, ppy, nl, nl ? (const int64_t *) bl.buf : NULL,
                       ow != Py_None ? bw.len / 8 : 0, ow != Py_None ? (const double *) bw.buf : NULL,
                       ol != Py_None ? 1 : 0);
    rel(&b); rel(&bl); rel(&bw);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ret_pooled(Gall (ntot nc), ntot, land, zeile, off int64, wcol int32, w | None, A (N nc), Rp (N)) -> None */
static PyObject *slc_ret_pooled(PyObject *self, PyObject *args)
{
    PyObject *o[8];
    long long ntot;
    int st;
    Py_buffer b[8] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLOOOOOOO", &o[0], &ntot, &o[1], &o[2], &o[3], &o[4], &o[5], &o[6], &o[7])) return NULL;
    int r = DBUF(o[0], &b[0], 0, -1, "Gall");
    if (r == 0) r = DBUF(o[1], &b[1], 0, -1, "land");
    const Py_ssize_t N = r == 0 ? b[1].len / 8 : 0, nc = (r == 0 && ntot > 0) ? (b[0].len / 8) / ntot : 0;
    if (r == 0) r = DBUF(o[2], &b[2], 0, N, "zeile");
    if (r == 0) r = LBUF(o[3], &b[3], 0, -1, "off");
    if (r == 0) r = IBUF(o[4], &b[4], 0, -1, "wcol");
    if (r == 0) r = hull_buf(o[5], &b[5], 0, 8, "d", b[4].len / 4, "w", 1);
    if (r == 0) r = DBUF(o[6], &b[6], 1, N * nc, "A");
    if (r == 0) r = DBUF(o[7], &b[7], 1, N, "Rp");
    if (r < 0) { rel_n(b, 8); return NULL; }
    ctx_init(&cx);
    st = sl_ret_pooled(&cx, ntot, nc, b[0].len / 8, (const double *) b[0].buf, N, (const double *) b[1].buf,
                       b[2].len / 8, (const double *) b[2].buf, b[3].len / 8, (const int64_t *) b[3].buf,
                       b[4].len / 4, (const int *) b[4].buf, o[5] == Py_None ? 0 : b[5].len / 8,
                       o[5] == Py_None ? NULL : (const double *) b[5].buf, b[6].len / 8, (double *) b[6].buf,
                       (double *) b[7].buf);
    rel_n(b, 8);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ret_shift(v, type, o int64 | None, target, ppy, out) -> shift */
static PyObject *slc_ret_shift(PyObject *self, PyObject *args)
{
    PyObject *o[3];
    int type, st;
    double target, ppy, sh = 0;
    Py_buffer b[3] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOddO", &o[0], &type, &o[1], &target, &ppy, &o[2])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "v") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8;
    int r = hull_buf(o[1], &b[1], 0, 8, "qlL", n, "o", 1);
    if (r == 0) r = DBUF(o[2], &b[2], 1, n, "out");
    if (r < 0) { rel_n(b, 3); return NULL; }
    ctx_init(&cx);
    st = sl_ret_shift(&cx, n, (const double *) b[0].buf, type, o[1] == Py_None ? 0 : b[1].len / 8,
                      o[1] == Py_None ? NULL : (const int64_t *) b[1].buf, target, ppy, (double *) b[2].buf, &sh);
    rel_n(b, 3);
    if (finish(&cx, st) < 0) return NULL;
    return PyFloat_FromDouble(sh);
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef LBUF
#undef IBUF

extern "C" {

PyMethodDef simlev_ext_gre_methods[] = {
    {"slc_ret_dep", slc_ret_dep, METH_VARARGS,
     "slc_ret_dep(day, unit, handel, X, na, Z, nz, drop_flat, regel, rows, R, Zo) -> (nr, code)  (seit 1.7.0)"},
    {"slc_ret_paar", slc_ret_paar, METH_VARARGS, "slc_ret_paar(b, a, art, out) -> None  (seit 1.7.0)"},
    {"slc_ret_opt", slc_ret_opt, METH_VARARGS,
     "slc_ret_opt(day, unit, handel, X, na, lo, hi, fenster, drop_partial, R, rows) -> (nr, ppy, partial, code, bad_col)"},
    {"slc_ret_roll_lo", slc_ret_roll_lo, METH_VARARGS, "slc_ret_roll_lo(day, unit, handel, rows, periods, lo) -> None"},
    {"slc_ret_period_gross", slc_ret_period_gross, METH_VARARGS,
     "slc_ret_period_gross(day, unit, X, nc, end, G) -> (ne, nrow, code, bad_col, bad_row, gap_n, gap_first)"},
    {"slc_ret_portfolio", slc_ret_portfolio, METH_VARARGS, "slc_ret_portfolio(G, nr, nall, len, col, w, M) -> None"},
    {"slc_ret_target", slc_ret_target, METH_VARARGS, "slc_ret_target(g, target, ppy) -> None"},
    {"slc_ret_pooled", slc_ret_pooled, METH_VARARGS,
     "slc_ret_pooled(Gall, ntot, land, zeile, off, wcol, w, A, Rp) -> None"},
    {"slc_ret_shift", slc_ret_shift, METH_VARARGS, "slc_ret_shift(v, type, o, target, ppy, out) -> shift"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

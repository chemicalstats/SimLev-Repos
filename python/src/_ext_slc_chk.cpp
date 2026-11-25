/*
 * src/_ext_slc_chk.cpp -- Huellen der Ausloeser und der Pruefung von Kursreihen (seit 1.6.7; core/slc_chk.h)
 *
 * rebalance_trigger (simlev/trigger.py) und series_check (simlev/data_prep.py). Felder als float64 (Matrizen in
 * Spaltenfolge), int32, int64 bzw. uint8; Ausgaben in vom Aufrufer angelegte numpy-Felder. Funde unbekannter Zahl: erst
 * ohne Felder zaehlen (None), dann fuellen. Die Python-Seite prueft die Eingaben und setzt die Texte. Gegenstuecke:
 * r/src/chk_r.cpp, julia/src/slib_chk.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_chk.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what, opt) hull_buf((o), (v), (w), 4, "il", (len), (what), (opt))

/* slc_trig_run(V (nleaf x n, Teil je Zeile), abs uint8, thr, grp int32, modus, regel, handel int32 | None, trig uint8) */
static PyObject *slc_trig_run(PyObject *self, PyObject *args)
{
    PyObject *V, *a, *t, *g, *h, *tr;
    int modus, regel, st;
    Py_buffer vV = {}, va = {}, vt = {}, vg = {}, vh = {}, vtr = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOiiOO", &V, &a, &t, &g, &modus, &regel, &h, &tr)) return NULL;
    if (DBUF(t, &vt, 0, -1, "thr") < 0) return NULL;
    const Py_ssize_t L = vt.len / 8;
    if (BBUF(a, &va, 0, L, "abs") < 0) { rel(&vt); return NULL; }
    if (IBUF(g, &vg, 0, L, "grp", 0) < 0) { rel(&vt); rel(&va); return NULL; }
    if (BBUF(tr, &vtr, 1, -1, "trig") < 0) { rel(&vt); rel(&va); rel(&vg); return NULL; }
    const Py_ssize_t n = vtr.len;
    if (DBUF(V, &vV, 0, n * L, "V") < 0) { rel(&vt); rel(&va); rel(&vg); rel(&vtr); return NULL; }
    if (IBUF(h, &vh, 0, n, "handel", 1) < 0) { rel(&vt); rel(&va); rel(&vg); rel(&vtr); rel(&vV); return NULL; }
    ctx_init(&cx);
    st = sl_trig_run(&cx, n, L, (const double *) vV.buf, (const unsigned char *) va.buf, (const double *) vt.buf,
                     (const int32_t *) vg.buf, modus, regel, h == Py_None ? NULL : (const int *) vh.buf,
                     (unsigned char *) vtr.buf);
    rel(&vt); rel(&va); rel(&vg); rel(&vtr); rel(&vV); rel(&vh);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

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
    st = sl_series_dates(&cx, vd.len / 8, (const double *) vd.buf, regel, &nf, voll ? (int32_t *) vo[0].buf : NULL,
                         voll ? (int *) vo[1].buf : NULL, voll ? (double *) vo[2].buf : NULL,
                         voll ? (double *) vo[3].buf : NULL, &gap);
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
    st = sl_series_scan(&cx, n, (const double *) vv.buf, h == Py_None ? NULL : (const int *) vh.buf, jump, revert,
                        (int64_t) stale, regel, &nf, voll ? (int32_t *) vo[0].buf : NULL, voll ? (int *) vo[1].buf : NULL,
                        voll ? (double *) vo[2].buf : NULL, voll ? (double *) vo[3].buf : NULL,
                        voll ? (double *) vo[4].buf : NULL, (int64_t *) vs.buf, &first, &last, &code, &wo);
    rel(&vv); rel(&vh); rel(&vs);
    for (k = 0; k < 5; k++) rel(&vo[k]);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Liiii)", (long long) nf, (int) first, (int) last, code, (int) wo);
}

PyMethodDef simlev_ext_slc_chk_methods[] = {
    {"slc_trig_run", slc_trig_run, METH_VARARGS, "slc_trig_run(V, abs, thr, grp, modus, regel, handel, trig)"},
    {"slc_series_dates", slc_series_dates, METH_VARARGS, "slc_series_dates(day, regel, row, type, value, info) -> (nf, gap)"},
    {"slc_series_scan", slc_series_scan, METH_VARARGS, "slc_series_scan(v, handel, jump, revert, stale, regel, row, type, value, info, info2, summ) -> (nf, first, last, code, wo)"},
    {NULL, NULL, 0, NULL}};

}  /* extern "C" */

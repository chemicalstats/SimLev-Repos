/*
 * src/_ext_slc_wd.cpp -- Huellen der Entnahmephase (seit 1.6.7; core/slc_wd.h)
 *
 * .draw_horizon (simlev/withdrawal.py): Laufzeiten ziehen. Felder als float64 bzw. int32; Ausgabe in ein vom Aufrufer
 * angelegtes numpy-Feld. Der Zufallszustand (32 Byte, beschreibbar) wird auf einer Kopie fortgeschrieben und nur bei
 * Erfolg zurueckgeschrieben. Seit 1.6.7 auch withdrawal_cohorts (Monatsraster, Kohorten) und withdrawal_paths
 * (Periodenwerte je Pfad, Inflation als Zahl); Ausgaben in vom Aufrufer angelegte Felder (float64, Zeilen int64).
 * Die Python-Seite prueft die Angaben. Gegenstuecke: r/src/wd_r.cpp, julia/src/slib_wd.jl.
 */
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_wd.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel */

/* slc_wd_draw_horizon(state | None, type, par (4), vals, prob | None, out int32) */
static PyObject *slc_wd_draw_horizon(PyObject *self, PyObject *args)
{
    PyObject *s, *p, *v, *pr, *o;
    int type, st;
    Py_buffer vs = {}, vp = {}, vv = {}, vpr = {}, vo = {};
    sl_rng r;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiOOOO", &s, &type, &p, &v, &pr, &o)) return NULL;
    if (s != Py_None) {
        if (hull_buf(s, &vs, 1, 1, "B", 32, "state", 0) < 0) return NULL;
        memcpy(r.s, vs.buf, 32);
    }
    if (hull_buf(p, &vp, 0, 8, "d", 4, "par", 0) < 0) { rel(&vs); return NULL; }
    if (hull_buf(v, &vv, 0, 8, "d", -1, "vals", 0) < 0) { rel(&vs); rel(&vp); return NULL; }
    const Py_ssize_t nv = vv.len / 8;
    if (hull_buf(pr, &vpr, 0, 8, "d", nv, "prob", 1) < 0) { rel(&vs); rel(&vp); rel(&vv); return NULL; }
    if (hull_buf(o, &vo, 1, 4, "il", -1, "out", 0) < 0) { rel(&vs); rel(&vp); rel(&vv); rel(&vpr); return NULL; }
    ctx_init(&cx);
    st = sl_wd_draw_horizon(&cx, s == Py_None ? NULL : &r, type, (const double *) vp.buf, (int64_t) nv,
                            (const double *) vv.buf, pr == Py_None ? NULL : (const double *) vpr.buf,
                            (int64_t) (vo.len / 4), (int32_t *) vo.buf);
    if (st == SL_OK && s != Py_None) memcpy(vs.buf, r.s, 32);
    rel(&vs); rel(&vp); rel(&vv); rel(&vpr); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define DOPT(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 1)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

static void rel_n(Py_buffer *v, int n) { for (int i = 0; i < n; i++) rel(&v[i]); }
static const double *dp(Py_buffer *v) { return v->obj ? (const double *) v->buf : NULL; }
static double *dw(Py_buffer *v) { return v->obj ? (double *) v->buf : NULL; }

/* slc_wd_monthly(day, price, infl_mode, infl | None, infl_zahl, cape | None, brate | None, ends int64 (n), mret (n),
 * minf (n), mcape (n) | None, mbrate (n) | None) -> (ne, code, bad, jahresdaten) */
static PyObject *slc_wd_monthly(PyObject *self, PyObject *args)
{
    PyObject *o[12];
    int im, st, code = 0, jd = 0;
    double iz;
    int64_t ne = 0, bd = 0;
    Py_buffer b[11] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOdOOOOOOO", &o[0], &o[1], &im, &o[2], &iz, &o[3], &o[4], &o[5], &o[6], &o[7], &o[8],
                          &o[9])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day") < 0) return NULL;
    const Py_ssize_t n = b[0].len / 8, n1 = n > 0 ? n : 1;
    int r = DBUF(o[1], &b[1], 0, n, "price");
    if (r == 0) r = DOPT(o[2], &b[2], 0, n, "infl");
    if (r == 0) r = DOPT(o[3], &b[3], 0, n, "cape");
    if (r == 0) r = DOPT(o[4], &b[4], 0, n, "brate");
    if (r == 0) r = LBUF(o[5], &b[5], 1, n1, "ends");
    if (r == 0) r = DBUF(o[6], &b[6], 1, n1, "mret");
    if (r == 0) r = DBUF(o[7], &b[7], 1, n1, "minf");
    if (r == 0) r = DOPT(o[8], &b[8], 1, n1, "mcape");
    if (r == 0) r = DOPT(o[9], &b[9], 1, n1, "mbrate");
    if (r < 0) { rel_n(b, 10); return NULL; }
    ctx_init(&cx);
    st = sl_wd_monthly(&cx, n, dp(&b[0]), dp(&b[1]), im, dp(&b[2]), iz, dp(&b[3]), dp(&b[4]), 0, &ne,
                       (int64_t *) b[5].buf, dw(&b[6]), dw(&b[7]), dw(&b[8]), dw(&b[9]), &code, &bd, &jd, NULL);
    rel_n(b, 10);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(LiLi)", (long long) ne, code, (long long) bd, jd);
}

/* slc_wd_cohorts(mret, minf, mcape | None, mbrate | None, len_m, mpp, step12, wrap, starts int64 (nm), R | None,
 * I | None, C | None, B | None) -> ns; R = None: nur ns und starts. R, I, C, B als C-Felder (ns, np) = spaltenweise */
static PyObject *slc_wd_cohorts(PyObject *self, PyObject *args)
{
    PyObject *o[9];
    long long lm;
    int mpp, s12, wr, st;
    int64_t ns = 0;
    Py_buffer b[9] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOLippOOOOO", &o[0], &o[1], &o[2], &o[3], &lm, &mpp, &s12, &wr, &o[4], &o[5], &o[6],
                          &o[7], &o[8])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "mret") < 0) return NULL;
    const Py_ssize_t nm = b[0].len / 8;
    int r = DBUF(o[1], &b[1], 0, nm, "minf");
    if (r == 0) r = DOPT(o[2], &b[2], 0, nm + 1, "mcape");
    if (r == 0) r = DOPT(o[3], &b[3], 0, nm + 1, "mbrate");
    if (r == 0) r = LBUF(o[4], &b[4], 1, nm > 0 ? nm : 1, "starts");
    for (int i = 5; r == 0 && i < 9; i++) r = DOPT(o[i], &b[i], 1, -1, "R/I/C/B");
    if (r < 0) { rel_n(b, 9); return NULL; }
    ctx_init(&cx);
    st = sl_wd_cohorts(&cx, nm, dp(&b[0]), dp(&b[1]), dp(&b[2]), dp(&b[3]), (int64_t) lm, mpp, s12, wr, &ns,
                       (int64_t *) b[4].buf, NULL, NULL, NULL, NULL);
    if (st == SL_OK && b[5].obj) {
        const Py_ssize_t need = (Py_ssize_t) (ns * (mpp > 0 ? lm / mpp : 0));
        for (int i = 5; i < 9; i++)
            if (b[i].obj && b[i].len / 8 != need) {
                rel_n(b, 9);
                PyErr_SetString(PyExc_TypeError, "interner Fehler: wd_cohorts: Ausgabe hat die falsche Laenge");
                return NULL;
            }
        st = sl_wd_cohorts(&cx, nm, dp(&b[0]), dp(&b[1]), dp(&b[2]), dp(&b[3]), (int64_t) lm, mpp, s12, wr, &ns,
                           (int64_t *) b[4].buf, dw(&b[5]), dw(&b[6]), dw(&b[7]), dw(&b[8]));
    }
    rel_n(b, 9);
    if (finish(&cx, st) < 0) return NULL;
    return PyLong_FromLongLong((long long) ns);
}

/* slc_wd_path_periods(day | None, ends int64, mode, v, out (ne - 1)) -> bad */
static PyObject *slc_wd_path_periods(PyObject *self, PyObject *args)
{
    PyObject *o[4];
    int mode, st, bad = 0;
    Py_buffer b[4] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiOO", &o[0], &o[1], &mode, &o[2], &o[3])) return NULL;
    if (DBUF(o[2], &b[2], 0, -1, "v") < 0) return NULL;
    const Py_ssize_t n = b[2].len / 8;
    int r = DOPT(o[0], &b[0], 0, n, "day");
    if (r == 0) r = LBUF(o[1], &b[1], 0, -1, "ends");
    const Py_ssize_t ne = r == 0 ? b[1].len / 8 : 0;
    if (r == 0) r = DBUF(o[3], &b[3], 1, ne > 1 ? ne - 1 : 0, "out");
    if (r < 0) { rel_n(b, 4); return NULL; }
    ctx_init(&cx);
    st = sl_wd_path_periods(&cx, n, dp(&b[0]), ne, (const int64_t *) b[1].buf, mode, dp(&b[2]), dw(&b[3]), &bad);
    rel_n(b, 4);
    if (finish(&cx, st) < 0) return NULL;
    return PyBool_FromLong(bad);
}

/* slc_wd_infl_const(day_ends, infl, f (ne - 1)) */
static PyObject *slc_wd_infl_const(PyObject *self, PyObject *args)
{
    PyObject *o[2];
    double infl;
    int st;
    Py_buffer b[2] = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OdO", &o[0], &infl, &o[1])) return NULL;
    if (DBUF(o[0], &b[0], 0, -1, "day_ends") < 0) return NULL;
    const Py_ssize_t ne = b[0].len / 8;
    if (DBUF(o[1], &b[1], 1, ne > 1 ? ne - 1 : 0, "f") < 0) { rel(&b[0]); return NULL; }
    ctx_init(&cx);
    st = sl_wd_infl_const(&cx, ne, dp(&b[0]), infl, dw(&b[1]));
    rel_n(b, 2);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

PyMethodDef simlev_ext_slc_wd_methods[] = {
    {"slc_wd_draw_horizon", slc_wd_draw_horizon, METH_VARARGS,
     "slc_wd_draw_horizon(state | None, type, par, vals, prob | None, out_int32)  (.draw_horizon, seit 1.6.7)"},
    {"slc_wd_monthly", slc_wd_monthly, METH_VARARGS,
     "slc_wd_monthly(day, price, infl_mode, infl, infl_zahl, cape, brate, ends, mret, minf, mcape, mbrate) -> (ne, code, bad, jahresdaten)"},
    {"slc_wd_cohorts", slc_wd_cohorts, METH_VARARGS,
     "slc_wd_cohorts(mret, minf, mcape, mbrate, len_m, mpp, step12, wrap, starts, R, I, C, B) -> ns"},
    {"slc_wd_path_periods", slc_wd_path_periods, METH_VARARGS, "slc_wd_path_periods(day, ends, mode, v, out) -> bad"},
    {"slc_wd_infl_const", slc_wd_infl_const, METH_VARARGS, "slc_wd_infl_const(day_ends, infl, f)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

/* python/src/_ext_gfe.cpp -- Hüllen des Bereichs GFE im Modul simlev._ext (Methodentabelle simlev_ext_gfe_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
#include "core/slk_gfe_research.h"
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

namespace {

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)

PyObject* r_rmean(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    int n;
    const char* fn = "roll_mean_core";
    if (!PyArg_ParseTuple(args, "OiO:roll_mean_core", &ox, &n, &oout)) return nullptr;
    ext::Buf x, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (!ext::run([&] {
            ext::Vec r = simlev::roll_mean_core(ext::vec(x), n);
            ext::put(out, r.ptr, r.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

PyObject* r_rcov(PyObject*, PyObject* args) {
    PyObject *ox, *oy, *oout;
    int n;
    const char* fn = "roll_cov_core";
    if (!PyArg_ParseTuple(args, "OOiO:roll_cov_core", &ox, &oy, &n, &oout)) return nullptr;
    ext::Buf x, y, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oy, y, 'd', false, fn, "y") ||
        !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (!ext::run([&] {
            ext::Vec r = simlev::roll_cov_core(ext::vec(x), ext::vec(y), n);
            ext::put(out, r.ptr, r.len);
        })) return nullptr;
    Py_RETURN_NONE;
}

// Rollierendes Maximum (seit 1.6.3): out[i] = max(x[max(0, i - w + 1) .. i]), NaN als -Inf; w >= 1, zero 0 oder 1
PyObject* r_rmax(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    Py_ssize_t w;
    int zero;
    const char* fn = "roll_max_core";
    if (!PyArg_ParseTuple(args, "OniO:roll_max_core", &ox, &w, &zero, &oout)) return nullptr;
    ext::Buf x, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(oout, out, 'd', true, fn, "out", x.n)) return nullptr;
    if (w < 1 || (zero != 0 && zero != 1)) {
        PyErr_SetString(PyExc_ValueError, "roll_max_core: Fenster muss >= 1 und zero 0 oder 1 sein");
        return nullptr;
    }
    if (!ext::run([&] { simlev::roll_max_core(x.n, x.d(), w, zero, out.d()); })) return nullptr;
    Py_RETURN_NONE;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_boo.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts nach der Rechnung (py_warn).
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

#include "core/slc_gkx_ctx.h"
#include "core/slc_gfe_boot.h"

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

/* ── ohne Zufall ── */

static PyObject *slc_rolling_vol(PyObject *self, PyObject *args)
{
    PyObject *x, *o;
    int w, st;
    Py_ssize_t n;
    bufs B = {};
    const double *xp; double *op; sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiO", &x, &w, &o)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    op = DW(o, n, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_rolling_vol(&cx, (int64_t) n, xp, w, op);
    bufs_free(&B);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* seit 1.6.5: Fenster in Kalendertagen */
static PyObject *slc_rolling_vol_days(PyObject *self, PyObject *args)
{
    PyObject *x, *d, *o;
    double days;
    int st;
    Py_ssize_t n;
    bufs B = {};
    const double *xp, *dp; double *op; sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOdO", &x, &d, &days, &o)) return NULL;
    xp = (const double *) buf(&B, x, 0, 'd', -1, &n, "x"); FAIL_IF(!xp);
    dp = (const double *) buf(&B, d, 0, 'd', n, NULL, "day"); FAIL_IF(!dp);
    op = DW(o, n, "Ausgabe"); FAIL_IF(!op);
    ctx_init(&cx);
    st = sl_rolling_vol_days(&cx, (int64_t) n, xp, dp, days, op);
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
#undef BC_PA
#undef BC_PARSE
#undef BOOT_DONE

extern "C" {

PyMethodDef simlev_ext_gfe_methods[] = {
    {"roll_mean_core", r_rmean, METH_VARARGS, "roll_mean_core(x, n, out)"},
    {"roll_cov_core", r_rcov, METH_VARARGS, "roll_cov_core(x, y, n, out)"},
    {"roll_max_core", r_rmax, METH_VARARGS, "roll_max_core(x, w, zero, out): rollierendes Maximum (NaN als -Inf)"},
    {"slc_rolling_vol", slc_rolling_vol, METH_VARARGS, "rollierende Volatilität"},
    {"slc_rolling_vol_days", slc_rolling_vol_days, METH_VARARGS, "rollierende Volatilität, Fenster in Kalendertagen"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

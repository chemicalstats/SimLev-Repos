/* python/src/_ext_gfm.cpp -- Hüllen des Bereichs GFM im Modul simlev._ext (Methodentabelle simlev_ext_gfm_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <math.h>
#include <stdint.h>
#include <string.h>

#include <vector>

#include "core/slc_gnu_rbase2.h"

extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf2(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                           Py_ssize_t len, const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, len, what, 0); }

#define DBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "d", (len), (what))
#define LBUF(o, v, w, len, what) get_buf2((o), (v), (w), 8, "qlL", (len), (what))
#define NITEMS(v) ((Py_ssize_t) ((v).len / (v).itemsize))

/* Texte des Kerns (Puffer, Grenzen) als Liste von str; Puffer freigeben */
static PyObject *str_list(char *buf, int64_t *off, int64_t n)
{
    PyObject *l = PyList_New((Py_ssize_t) n);
    int64_t i;
    if (l)
        for (i = 0; i < n; i++) {
            /* seit 1.6.4 ungültige Bytes (z. B. nach %.1s) wie R erhalten statt still verwerfen */
            PyObject *s = PyUnicode_DecodeUTF8(buf + off[i], (Py_ssize_t) (off[i + 1] - off[i]), "surrogateescape");
            if (!s) { Py_DECREF(l); l = NULL; break; }
            PyList_SET_ITEM(l, (Py_ssize_t) i, s);
        }
    sl_r_free(buf);
    sl_r_free(off);
    return l;
}

/* optionale NA-Maske (bool/uint8, Länge n) */
static int na_mask(PyObject *o, Py_buffer *v, Py_ssize_t n)
{
    if (o == Py_None) return 0;
    if (PyObject_GetBuffer(o, v, PyBUF_C_CONTIGUOUS | PyBUF_FORMAT) < 0) return -1;
    if (v->itemsize != 1 || v->len != n) {
        PyBuffer_Release(v);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: NA-Maske hat den falschen Typ");
        return -1;
    }
    return 0;
}

/* formatReal: (x, na, digits, nsmall, scipen) -> (w, d, e) (C-Namen py_* hier und bei encodeReal: slc_r_* sind die
 * inneren Kernfunktionen) */
static PyObject *py_r_format_real(PyObject *self, PyObject *args)
{
    PyObject *x, *na;
    int digits, nsmall, scipen, w = 0, d = 0, e = 0, st;
    Py_buffer vx = {}, vn = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiii", &x, &na, &digits, &nsmall, &scipen)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (na_mask(na, &vn, NITEMS(vx)) < 0) { rel(&vx); return NULL; }
    sl_ctx_init(&cx);
    st = sl_r_format_real(&cx, NITEMS(vx), (const double *) vx.buf, vn.obj ? (int64_t) vn.len : 0,
                          vn.obj ? (const unsigned char *) vn.buf : NULL, digits, nsmall, scipen, &w, &d, &e);
    rel(&vx); rel(&vn);
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return Py_BuildValue("iii", w, d, e);
}

/* encodeReal: (x, na, w, d, e, dec, nastr, drop0) -> list[str] */
static PyObject *py_r_encode_real(PyObject *self, PyObject *args)
{
    PyObject *x, *na;
    int w, d, e, drop0, st;
    const char *dec, *nastr;
    char *buf = NULL;
    int64_t *off = NULL, n;
    Py_buffer vx = {}, vn = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOiiissp", &x, &na, &w, &d, &e, &dec, &nastr, &drop0)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (na_mask(na, &vn, NITEMS(vx)) < 0) { rel(&vx); return NULL; }
    n = NITEMS(vx);   /* seit 1.6.5 (gleiche Art): Länge vor der Freigabe merken */
    sl_ctx_init(&cx);
    st = sl_r_encode_real(&cx, n, (const double *) vx.buf, vn.obj ? (int64_t) vn.len : 0,
                          vn.obj ? (const unsigned char *) vn.buf : NULL, w, d, e, dec, nastr, drop0, &buf, &off);
    rel(&vx); rel(&vn);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return str_list(buf, off, n);
}

/* as.character für Doubles: (x, scipen, dec) -> list[str] ("NA" für NA) */
static PyObject *slc_r_as_character_real(PyObject *self, PyObject *args)
{
    PyObject *x;
    int scipen, st;
    const char *dec;
    char *buf = NULL;
    int64_t *off = NULL, n;
    Py_buffer vx = {};
    (void) self;
    if (!PyArg_ParseTuple(args, "Ois", &x, &scipen, &dec)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    n = NITEMS(vx);   /* seit 1.6.5: Länge vor der Freigabe des Puffers merken */
    st = sl_r_as_character_real(n, (const double *) vx.buf, scipen, dec, &buf, &off);
    rel(&vx);
    if (st) return PyErr_NoMemory();
    return str_list(buf, off, n);
}

/* formatC: (x, isint, width, digits, format, flag, istrlen) -> list[str] */
static PyObject *slc_r_str_signif(PyObject *self, PyObject *args)
{
    PyObject *x, *il;
    int isint, width, digits, st;
    const char *format, *flag;
    char *buf = NULL;
    int64_t *off = NULL, n;
    Py_buffer vx = {}, vi = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OpiissO", &x, &isint, &width, &digits, &format, &flag, &il)) return NULL;
    if (DBUF(x, &vx, 0, -1, "x") < 0) return NULL;
    if (LBUF(il, &vi, 0, NITEMS(vx), "istrlen") < 0) { rel(&vx); return NULL; }
    sl_ctx_init(&cx);
    n = NITEMS(vx);   /* seit 1.6.5 (gleiche Art): Länge vor der Freigabe merken */
    st = sl_r_str_signif(&cx, n, (const double *) vx.buf, isint, width, digits, format, flag, (int64_t) NITEMS(vi),
                         (const int64_t *) vi.buf, &buf, &off);
    rel(&vx); rel(&vi);
    if (st == SL_ENOMEM) return PyErr_NoMemory();
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); return NULL; }
    return str_list(buf, off, n);
}

/* sprintf: (fmts, args, scipen, dec) -> (list[str], nunused); fmts: Liste aus str/None; args: Liste aus
 * (typ, daten, texte) mit daten int32/float64-Puffer, float bzw. int (ein Wert) oder None (character) und texte Liste aus
 * str/None oder None */
static PyObject *slc_r_sprintf(PyObject *self, PyObject *args)
{
    PyObject *fl, *al, *res = NULL;
    int scipen, st, nunused = 0;
    const char *dec;
    Py_ssize_t nf, na, k, i;
    char *buf = NULL;
    int64_t *off = NULL, nout = 0;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "O!O!is", &PyList_Type, &fl, &PyList_Type, &al, &scipen, &dec)) return NULL;
    nf = PyList_GET_SIZE(fl);
    na = PyList_GET_SIZE(al);
    if (na > 2147483647) {   /* Zahl der Argumente (int): Meldung statt stillem Abschneiden */
        PyErr_Format(PyExc_ValueError, "interner Fehler: sl_r_sprintf: nargs = %zd außerhalb [0, 2147483647]", na);
        return NULL;
    }
    std::vector<const char *> fmts((size_t) nf + 1);
    std::vector<int> types((size_t) na + 1);
    std::vector<int64_t> lens((size_t) na + 1);
    std::vector<const void *> data((size_t) na + 1);
    std::vector<const char *const *> strs((size_t) na + 1);
    std::vector<std::vector<const char *>> sbufs((size_t) na + 1);
    std::vector<Py_buffer> views((size_t) na + 1);
    std::vector<double> dstore((size_t) na + 1);
    std::vector<int32_t> istore((size_t) na + 1);
    for (k = 0; k < na; k++) views[(size_t) k] = Py_buffer{};
    for (k = 0; k < nf; k++) {
        PyObject *o = PyList_GET_ITEM(fl, k);
        fmts[(size_t) k] = o == Py_None ? NULL : PyUnicode_AsUTF8(o);
        if (o != Py_None && !fmts[(size_t) k]) return NULL;
    }
    for (k = 0; k < na; k++) {
        PyObject *t = PyList_GET_ITEM(al, k), *d, *s;
        int ty;
        if (!PyTuple_Check(t) || PyTuple_GET_SIZE(t) != 3) { PyErr_SetString(PyExc_TypeError, "interner Fehler: Argument"); goto out; }
        ty = (int) PyLong_AsLong(PyTuple_GET_ITEM(t, 0));
        d = PyTuple_GET_ITEM(t, 1);
        s = PyTuple_GET_ITEM(t, 2);
        types[(size_t) k] = ty;
        if (PyFloat_Check(d)) {   /* Skalar ohne Puffer (schneller Weg von r_sprintf) */
            dstore[(size_t) k] = PyFloat_AS_DOUBLE(d);
            data[(size_t) k] = &dstore[(size_t) k];
            lens[(size_t) k] = 1;
        } else if (PyLong_Check(d)) {
            istore[(size_t) k] = (int32_t) PyLong_AsLong(d);
            data[(size_t) k] = &istore[(size_t) k];
            lens[(size_t) k] = 1;
        } else if (d != Py_None) {
            if (ty == SL_RS_DBL || ty == SL_RS_DATE) {
                if (DBUF(d, &views[(size_t) k], 0, -1, "Daten") < 0) goto out;
            } else if (get_buf2(d, &views[(size_t) k], 0, 4, "i", -1, "Daten") < 0) {
                goto out;
            }
            data[(size_t) k] = views[(size_t) k].buf;
            lens[(size_t) k] = NITEMS(views[(size_t) k]);
        }
        if (s != Py_None) {
            Py_ssize_t m = PyList_GET_SIZE(s);
            sbufs[(size_t) k].resize((size_t) m + 1);
            for (i = 0; i < m; i++) {
                PyObject *o = PyList_GET_ITEM(s, i);
                sbufs[(size_t) k][(size_t) i] = o == Py_None ? NULL : PyUnicode_AsUTF8(o);
                if (o != Py_None && !sbufs[(size_t) k][(size_t) i]) goto out;
            }
            strs[(size_t) k] = sbufs[(size_t) k].data();
            if (d == Py_None) lens[(size_t) k] = m;
        } else {
            strs[(size_t) k] = NULL;
        }
    }
    sl_ctx_init(&cx);
    /* Zeigerfelder mit na belegten Plätzen (Vektoren mit einem Platz Reserve); strs[k] NULL ohne Texte */
    st = sl_r_sprintf(&cx, nf, fmts.data(), (int) na, types.data(), (int64_t) lens.size() - 1, lens.data(),
                      (int64_t) data.size() - 1, data.data(), (int64_t) strs.size() - 1, strs.data(), scipen, dec,
                      &buf, &off, &nout, &nunused);
    if (st == SL_ENOMEM) { PyErr_NoMemory(); goto out; }
    if (st) { PyErr_SetString(PyExc_ValueError, cx.msg); goto out; }
    {
        PyObject *l = str_list(buf, off, nout);
        if (l) res = Py_BuildValue("Ni", l, nunused);
    }
out:
    for (k = 0; k < na; k++) rel(&views[(size_t) k]);
    return res;
}

}  /* extern "C" */

#undef DBUF
#undef LBUF
#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gfm_methods[] = {
    {"slc_r_format_real", py_r_format_real, METH_VARARGS, "slc_r_format_real(x, na, digits, nsmall, scipen) -> (w, d, e)"},
    {"slc_r_encode_real", py_r_encode_real, METH_VARARGS, "slc_r_encode_real(x, na, w, d, e, dec, nastr, drop0) -> list"},
    {"slc_r_as_character_real", slc_r_as_character_real, METH_VARARGS, "slc_r_as_character_real(x, scipen, dec) -> list"},
    {"slc_r_str_signif", slc_r_str_signif, METH_VARARGS, "slc_r_str_signif(x, isint, width, digits, format, flag, istrlen) -> list"},
    {"slc_r_sprintf", slc_r_sprintf, METH_VARARGS, "slc_r_sprintf(fmts, args, scipen, dec) -> (list, nunused)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

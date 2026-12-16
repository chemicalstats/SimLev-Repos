/* python/src/_ext_gzu.cpp -- Hüllen des Bereichs GZU im Modul simlev._ext (Methodentabelle simlev_ext_gzu_methods am Ende, zusammengeführt in _ext.cpp). */

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_gkx_ctx.h"
#include "core/slc_gzu_rng.h"

/* Methodentabelle mit C-Bindung (Deklaration in _ext_common.h) */
extern "C" {

#include "_ext_slc_hull.h"   /* py_interrupted, ctx_init, finish, hull_buf, rel (seit 1.6.3) */
static inline int get_buf(PyObject *o, Py_buffer *v, int writable, Py_ssize_t itemsize, const char *fmts,
                          const char *what)
{ return hull_buf(o, v, writable, itemsize, fmts, -1, what, 0); }

static int get_state(PyObject *o, Py_buffer *v, sl_rng *r)
{
    if (PyObject_GetBuffer(o, v, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return -1;
    if (v->len != 32) {
        PyBuffer_Release(v);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben");
        return -1;
    }
    memcpy(r->s, v->buf, 32);
    return 0;
}

static void put_state(Py_buffer *v, const sl_rng *r) { memcpy(v->buf, r->s, 32); }

#define NITEMS(v) ((v).len / (v).itemsize)

/* ── Zustand ── */

static PyObject *slc_seed(PyObject *self, PyObject *args)
{
    PyObject *st;
    long long seed;
    Py_buffer v;
    sl_rng r;
    (void) self;
    if (!PyArg_ParseTuple(args, "OL", &st, &seed)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    sl_rng_seed(&r, (int64_t) seed);
    put_state(&v, &r);
    PyBuffer_Release(&v);
    Py_RETURN_NONE;
}

static PyObject *slc_seed_entropy(PyObject *self, PyObject *args)
{
    PyObject *st;
    unsigned long long a, b, c;
    Py_buffer v;
    sl_rng r;
    (void) self;
    if (!PyArg_ParseTuple(args, "OKKK", &st, &a, &b, &c)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    sl_rng_seed_entropy(&r, (uint64_t) a, (uint64_t) b, (uint64_t) c);
    put_state(&v, &r);
    PyBuffer_Release(&v);
    Py_RETURN_NONE;
}

static PyObject *slc_streams(PyObject *self, PyObject *args)
{
    PyObject *st, *out;
    Py_buffer v, o;
    sl_rng r;
    sl_ctx cx;
    int rc;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &st, &out)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    if (PyObject_GetBuffer(out, &o, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) { PyBuffer_Release(&v); return NULL; }
    if (o.len % 32 != 0) {
        PyBuffer_Release(&v); PyBuffer_Release(&o);
        PyErr_SetString(PyExc_TypeError, "interner Fehler: Stromfeld muss ein Vielfaches von 32 Byte sein");
        return NULL;
    }
    ctx_init(&cx);
    rc = sl_rng_streams(&cx, &r, (int64_t) (o.len / 32), (sl_rng *) o.buf);
    PyBuffer_Release(&v);
    PyBuffer_Release(&o);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_seed31(PyObject *self, PyObject *args)
{
    PyObject *st;
    Py_buffer v;
    sl_rng r;
    int32_t k;
    (void) self;
    if (!PyArg_ParseTuple(args, "O", &st)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    k = sl_rng_seed31(&r);
    put_state(&v, &r);
    PyBuffer_Release(&v);
    return PyLong_FromLong((long) k);
}

static PyObject *slc_u64(PyObject *self, PyObject *args)
{
    PyObject *st, *out;
    Py_buffer v, o;
    sl_rng r;
    Py_ssize_t i, n;
    uint64_t *p;
    (void) self;
    if (!PyArg_ParseTuple(args, "OO", &st, &out)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    if (get_buf(out, &o, 1, 8, "QLK", "Ausgabe (uint64)") < 0) { PyBuffer_Release(&v); return NULL; }
    n = NITEMS(o);
    p = (uint64_t *) o.buf;
    for (i = 0; i < n; i++) p[i] = sl_rng_next(&r);
    put_state(&v, &r);
    PyBuffer_Release(&v);
    PyBuffer_Release(&o);
    Py_RETURN_NONE;
}

/* ── Ziehungen ── */

typedef int (*draw2_fn)(sl_ctx *, sl_rng *, int64_t, double, double, double *);
typedef int (*draw1_fn)(sl_ctx *, sl_rng *, int64_t, double, double *);

static PyObject *draw(PyObject *args, draw1_fn f1, draw2_fn f2)
{
    PyObject *st, *out;
    double a, b = 0.0;
    Py_buffer v, o;
    sl_rng r;
    sl_ctx cx;
    int rc;
    if (f2 ? !PyArg_ParseTuple(args, "OOdd", &st, &out, &a, &b) : !PyArg_ParseTuple(args, "OOd", &st, &out, &a))
        return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    if (get_buf(out, &o, 1, 8, "d", "Ausgabe (float64)") < 0) { PyBuffer_Release(&v); return NULL; }
    ctx_init(&cx);
    rc = f2 ? f2(&cx, &r, (int64_t) NITEMS(o), a, b, (double *) o.buf)
            : f1(&cx, &r, (int64_t) NITEMS(o), a, (double *) o.buf);
    if (rc == SL_OK) put_state(&v, &r);
    PyBuffer_Release(&v);
    PyBuffer_Release(&o);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

static PyObject *slc_runif(PyObject *s, PyObject *a) { (void) s; return draw(a, NULL, sl_runif); }
static PyObject *slc_rnorm(PyObject *s, PyObject *a) { (void) s; return draw(a, NULL, sl_rnorm); }
static PyObject *slc_rgamma(PyObject *s, PyObject *a) { (void) s; return draw(a, NULL, sl_rgamma); }
static PyObject *slc_rexp(PyObject *s, PyObject *a) { (void) s; return draw(a, sl_rexp, NULL); }
static PyObject *slc_rgeom(PyObject *s, PyObject *a) { (void) s; return draw(a, sl_rgeom, NULL); }
static PyObject *slc_rchisq(PyObject *s, PyObject *a) { (void) s; return draw(a, sl_rchisq, NULL); }

static PyObject *slc_sample(PyObject *self, PyObject *args)
{
    PyObject *st, *out, *prob;
    long long n;
    int replace, rc;
    Py_buffer v, o, pb;
    sl_rng r;
    sl_ctx cx;
    const double *pp = NULL;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOLpO", &st, &out, &n, &replace, &prob)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    if (get_buf(out, &o, 1, 4, "il", "Ausgabe (int32)") < 0) { PyBuffer_Release(&v); return NULL; }
    if (prob != Py_None) {
        if (get_buf(prob, &pb, 0, 8, "d", "prob (float64)") < 0) { PyBuffer_Release(&v); PyBuffer_Release(&o); return NULL; }
        if (NITEMS(pb) != n) {
            PyBuffer_Release(&v); PyBuffer_Release(&o); PyBuffer_Release(&pb);
            PyErr_SetString(PyExc_ValueError, "sample: Länge von prob passt nicht zu n");
            return NULL;
        }
        pp = (const double *) pb.buf;
    }
    ctx_init(&cx);
    rc = sl_sample(&cx, &r, (int64_t) n, (int64_t) NITEMS(o), replace, pp ? (int64_t) NITEMS(pb) : 0, pp,
                   (int32_t *) o.buf);
    if (rc == SL_OK) put_state(&v, &r);
    PyBuffer_Release(&v);
    PyBuffer_Release(&o);
    if (pp) PyBuffer_Release(&pb);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

/* Länderblöcke von bootstrap_pooled (seit 1.6.5; simlev/_boo_planning.py über _lib.pooled_draw):
 * slc_pooled_draw(state, ctry_out int32[nper n], row_out int32[nper n], nr int64[nc], cw float64[nc], L, nper, n) */
static PyObject *slc_pooled_draw(PyObject *self, PyObject *args)
{
    PyObject *st, *oc, *orw, *onr, *ocw;
    double L;
    long long nper, n;
    Py_buffer v, bc, br, bn, bw;
    sl_rng r;
    sl_ctx cx;
    int rc;
    (void) self;
    if (!PyArg_ParseTuple(args, "OOOOOdLL", &st, &oc, &orw, &onr, &ocw, &L, &nper, &n)) return NULL;
    if (get_state(st, &v, &r) < 0) return NULL;
    if (get_buf(oc, &bc, 1, 4, "il", "ctry (int32)") < 0) { PyBuffer_Release(&v); return NULL; }
    if (get_buf(orw, &br, 1, 4, "il", "row (int32)") < 0) { PyBuffer_Release(&v); PyBuffer_Release(&bc); return NULL; }
    if (get_buf(onr, &bn, 0, 8, "ql", "nr (int64)") < 0) {
        PyBuffer_Release(&v); PyBuffer_Release(&bc); PyBuffer_Release(&br); return NULL;
    }
    if (get_buf(ocw, &bw, 0, 8, "d", "cw (float64)") < 0) {
        PyBuffer_Release(&v); PyBuffer_Release(&bc); PyBuffer_Release(&br); PyBuffer_Release(&bn); return NULL;
    }
    if (NITEMS(bc) != nper * n || NITEMS(br) != nper * n || NITEMS(bw) != NITEMS(bn)) {
        PyBuffer_Release(&v); PyBuffer_Release(&bc); PyBuffer_Release(&br); PyBuffer_Release(&bn); PyBuffer_Release(&bw);
        PyErr_SetString(PyExc_ValueError, "pooled_draw: Längen passen nicht");
        return NULL;
    }
    ctx_init(&cx);
    rc = sl_pooled_draw(&cx, &r, (int64_t) NITEMS(bn), (const int64_t *) bn.buf, (int64_t) NITEMS(bw),
                        (const double *) bw.buf, L, (int64_t) nper, (int64_t) n, (int64_t) NITEMS(bc),
                        (int32_t *) bc.buf, (int64_t) NITEMS(br), (int32_t *) br.buf);
    if (rc == SL_OK) put_state(&v, &r);
    PyBuffer_Release(&v); PyBuffer_Release(&bc); PyBuffer_Release(&br); PyBuffer_Release(&bn); PyBuffer_Release(&bw);
    if (finish(&cx, rc) < 0) return NULL;
    Py_RETURN_NONE;
}

/* ── Verteilungen: (x, out, Parameter ...) ── */

typedef int (*unary_fn)(sl_ctx *, int64_t, const double *, double *);
typedef int (*norm_fn)(sl_ctx *, int64_t, const double *, double, double, int, double *);

}  /* extern "C" */

#undef NITEMS

extern "C" {

PyMethodDef simlev_ext_gzu_methods[] = {
    {"slc_seed", slc_seed, METH_VARARGS, "slc_seed(state, seed): Zustand aus seed (SplitMix64)"},
    {"slc_seed_entropy", slc_seed_entropy, METH_VARARGS, "slc_seed_entropy(state, t_ns, pid, counter)"},
    {"slc_streams", slc_streams, METH_VARARGS, "slc_streams(state, out): out[i] = J^(i+1)(state), je 32 Byte"},
    {"slc_seed31", slc_seed31, METH_VARARGS, "slc_seed31(state) -> naechster Startwert 0 ... 2^31-1"},
    {"slc_u64", slc_u64, METH_VARARGS, "slc_u64(state, out): rohe 64-Bit-Ausgaben"},
    {"slc_runif", slc_runif, METH_VARARGS, "slc_runif(state, out, a, b)"},
    {"slc_rnorm", slc_rnorm, METH_VARARGS, "slc_rnorm(state, out, mu, sd)"},
    {"slc_rgamma", slc_rgamma, METH_VARARGS, "slc_rgamma(state, out, shape, scale)"},
    {"slc_rexp", slc_rexp, METH_VARARGS, "slc_rexp(state, out, rate)"},
    {"slc_rgeom", slc_rgeom, METH_VARARGS, "slc_rgeom(state, out, p)"},
    {"slc_rchisq", slc_rchisq, METH_VARARGS, "slc_rchisq(state, out, df)"},
    {"slc_sample", slc_sample, METH_VARARGS, "slc_sample(state, out_int32, n, replace, prob_or_None)"},
    {"slc_pooled_draw", slc_pooled_draw, METH_VARARGS,
     "slc_pooled_draw(state, ctry_int32, row_int32, nr_int64, cw, L, nper, n)  (bootstrap_pooled, seit 1.6.5)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

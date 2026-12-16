/* python/src/_ext_ueb.cpp -- Hüllen des Bereichs UEB im Modul simlev._ext (Methodentabelle simlev_ext_ueb_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne und die Bausteine des
 * Verteilers research_vec (slk_iba_verteiler.h, nur in _ext_iba.cpp) bleiben ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

namespace {

/* Matrix nr x nc (Zeilen Py_ssize_t, Spalten int) */
bool mat_dims(const ext::Buf& b, Py_ssize_t nr, int nc, const char* fn, const char* name) {
    Py_ssize_t m = 0;
    if (nr < 0 || nc < 0 || __builtin_mul_overflow(nr, (Py_ssize_t) nc, &m) || m != b.n) {
        PyErr_Format(PyExc_ValueError, "%s: '%s' passt nicht zu %zd x %d.", fn, name, nr, nc);
        return false;
    }
    return true;
}

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)
bool warn_ctx(const sl_ctx& cx);   // Warnungen des Kontexts (unten)
PyObject* r_wf_windows(PyObject*, PyObject* args) {
    PyObject *oR, *oday, *ocols, *optr, *oidx, *opar, *orows, *osel, *oval, *otl;
    Py_ssize_t n;
    int N;
    const char* fn = "wf_windows";
    if (!PyArg_ParseTuple(args, "OniOOOOOOOOO:wf_windows", &oR, &n, &N, &oday, &ocols, &optr, &oidx, &opar, &orows, &osel,
                          &oval, &otl)) return nullptr;
    ext::Buf R, day, cols, pb, ib, par, rows, sel, val, tl;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, n, N, fn, "R") || !ext::get(oday, day, 'd', false, fn, "day", n) ||
        !ext::get(ocols, cols, 'i', false, fn, "cols", N) || !ext::get(opar, par, 'd', false, fn, "par", 10)) return nullptr;
    const double* q = par.d();
    std::vector<int64_t> ptr;
    const int32_t* idx = nullptr;
    if (optr != Py_None) {
        if (!(q[6] >= 0 && q[6] < 9007199254740992.0) ||
            !ext::get(optr, pb, 'd', false, fn, "nb_ptr", (Py_ssize_t) q[6] + 1) ||
            !ext::get(oidx, ib, 'i', false, fn, "nb_idx")) return nullptr;
        // Werte von nb_ptr ganzzahlig in [0, 2^53] vor der Umwandlung (falsch: interner Fehler)
        if (!ext::run([&] {
                for (Py_ssize_t i = 0; i < pb.n; ++i)
                    simlev::ueb_par_i64_(fn, "nb_ptr", pb.d()[i], 0, 9007199254740992.0);
            }, false)) return nullptr;
        ptr.assign(pb.d(), pb.d() + pb.n);
        if (!ptr.empty() && ptr.back() > (int64_t) ib.n) {
            PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_windows: nb_idx"); return nullptr;
        }
        idx = ib.i();
    }
    int32_t *pr = nullptr, *ps = nullptr;
    double* pv = nullptr;
    int64_t nw = 0;
    if (orows != Py_None) {
        if (!ext::get(osel, sel, 'i', true, fn, "sel")) return nullptr;
        nw = (int64_t) sel.n;
        if (!ext::get(orows, rows, 'i', true, fn, "rows", 3 * nw) || !ext::get(oval, val, 'd', true, fn, "val", 8 * nw) ||
            !ext::get(otl, tl, 'i', true, fn, "tl", N)) return nullptr;
        pr = rows.i(); ps = sel.i(); pv = val.d();
    }
    bool ok = true;
    int code = 0;
    int64_t nf = 0, nv = 0, wo = 0;
    std::vector<unsigned char> t((size_t) N);
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            // ganzzahlige Steuerwerte erst nach der Bereichspruefung des Kerns umwandeln (falsch: interner Fehler)
            const int anchored = simlev::por_par_int_(fn, "par[3]", q[3], 0, 1);
            const int metric = simlev::por_par_int_(fn, "par[4]", q[4], 0, 3);
            const int corr = simlev::por_par_int_(fn, "par[5]", q[5], 0, 2);
            const int64_t nres = simlev::ueb_par_i64_(fn, "par[6]", q[6], 0, 9007199254740992.0);
            const int regel = simlev::por_par_int_(fn, "par[8]", q[8], 0, 1);
            const int art = simlev::por_par_int_(fn, "par[9]", q[9], 0, 0);
            ok = simlev::wf_windows(n, N, (int64_t) R.n, R.d(), (int64_t) day.n, day.d(), q[0], q[1], q[2], anchored,
                                    metric, corr, nres, (int64_t) cols.n, cols.i(), (int64_t) ptr.size(),
                                    ptr.empty() ? nullptr : ptr.data(), idx ? (int64_t) ib.n : 0, idx, q[7], regel, art,
                                    &nw, (int64_t) rows.n, pr, (int64_t) sel.n, ps, (int64_t) val.n, pv, &nf, &nv,
                                    t.data(), &code, &wo, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_windows"); return nullptr; }
    if (pr) for (int k = 0; k < N; ++k) tl.i()[k] = t[(size_t) k];
    if (!warn_ctx(cx)) return nullptr;
    return Py_BuildValue("LLLiL", (long long) nw, (long long) nf, (long long) nv, code, (long long) wo);
}

// wf_series(R, n, N, day, rows, sel, val, trow, series, out) -> m (seit 1.7.0): rows int32 nw x 3, sel int32 nw, val
// nw x 8; trow int32 n Plaetze, series 3 n Plaetze (genutzt m x 3 spaltenweise), out 10 (hind, cagr 3, yrs, smry 5)
PyObject* r_wf_series(PyObject*, PyObject* args) {
    PyObject *oR, *oday, *orows, *osel, *oval, *otr, *ose, *oout;
    Py_ssize_t n;
    int N;
    const char* fn = "wf_series";
    if (!PyArg_ParseTuple(args, "OniOOOOOOO:wf_series", &oR, &n, &N, &oday, &orows, &osel, &oval, &otr, &ose, &oout))
        return nullptr;
    ext::Buf R, day, rows, sel, val, tr, se, out;
    if (!ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, n, N, fn, "R") || !ext::get(oday, day, 'd', false, fn, "day", n) ||
        !ext::get(osel, sel, 'i', false, fn, "sel")) return nullptr;
    const int64_t nw = (int64_t) sel.n;
    if (!ext::get(orows, rows, 'i', false, fn, "rows", 3 * nw) || !ext::get(oval, val, 'd', false, fn, "val", 8 * nw) ||
        !ext::get(otr, tr, 'i', true, fn, "trow", n) || !ext::get(ose, se, 'd', true, fn, "series", 3 * (Py_ssize_t) n) ||
        !ext::get(oout, out, 'd', true, fn, "out", 10)) return nullptr;
    bool ok = true;
    int64_t m = 0;
    int32_t h = 0;
    double* o = out.d();
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            ok = simlev::wf_series(n, N, (int64_t) R.n, R.d(), (int64_t) day.n, day.d(), nw, (int64_t) rows.n, rows.i(),
                                   (int64_t) sel.n, sel.i(), (int64_t) val.n, val.d(), &m, tr.i(), (int64_t) se.n,
                                   se.d(), &h, (int64_t) out.n - 1, o + 1, o + 4, (int64_t) out.n - 5, o + 5, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: wf_series"); return nullptr; }
    o[0] = h;
    return PyLong_FromLongLong((long long) m);
}

PyObject* r_pbo_cscv(PyObject*, PyObject* args) {
    PyObject *oB, *oT, *oc, *ol, *oi, *oo, *om;
    double half;
    int metric, S, N;
    const char* fn = "pbo_cscv";
    if (!PyArg_ParseTuple(args, "OOOdiiiOOOO:pbo_cscv", &oB, &oT, &oc, &half, &metric, &S, &N, &ol, &oi, &oo, &om))
        return nullptr;
    if (S < 2 || S % 2 || N < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    if (metric < 0 || metric > 3) {   // seit 1.6.4 wie die Julia-Huelle
        PyErr_Format(PyExc_ValueError, "%s: metric muss 0, 1, 2 oder 3 sein", fn);
        return nullptr;
    }
    ext::Buf B, T, cb, lam, isb, oosb, oosm;
    if (!ext::get(oB, B, 'd', false, fn, "B", (Py_ssize_t) 5 * S * N) || !ext::get(oT, T, 'd', false, fn, "T", (Py_ssize_t) 5 * N) ||
        !ext::get(oc, cb, 'i', false, fn, "combos")) return nullptr;
    if (cb.n % (S / 2)) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    const Py_ssize_t C = cb.n / (S / 2);
    for (Py_ssize_t i = 0; i < cb.n; i++)
        if (cb.i()[i] < 1 || cb.i()[i] > S) {
            PyErr_Format(PyExc_ValueError, "%s: Block ausserhalb 1..%d", fn, S);
            return nullptr;
        }
    if (!ext::get(ol, lam, 'd', true, fn, "lam", C) || !ext::get(oi, isb, 'd', true, fn, "isb", C) ||
        !ext::get(oo, oosb, 'd', true, fn, "oosb", C) || !ext::get(om, oosm, 'd', true, fn, "oosm", C)) return nullptr;
    if (!ext::run([&] {
            simlev::pbo_cscv(S, N, C, (int64_t) B.n, B.d(), (int64_t) T.n, T.d(), (int64_t) cb.n, cb.i(), half, metric,
                             lam.d(), isb.d(), oosb.d(), oosm.d());
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Block
    Py_RETURN_NONE;
}

// ---------------------------------------------------------------------------
// Seit 1.7.0: sharpe_test, overfit_reality_check und der Bootstrap von tail_regression. Zufallszustand als schreibbarer
// Puffer von 32 Byte (wie _ext_boo.cpp): Rechnung auf einer Kopie, Rueckschreiben nur bei Erfolg. Mit GIL
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts wie research_vec.
// ---------------------------------------------------------------------------

struct State {
    Py_buffer view;
    bool held = false;
    State() { std::memset(&view, 0, sizeof view); }
    ~State() { if (held) PyBuffer_Release(&view); }
};

bool get_state(PyObject* o, State& st, sl_rng* r) {
    if (PyObject_GetBuffer(o, &st.view, PyBUF_C_CONTIGUOUS | PyBUF_WRITABLE) < 0) return false;
    st.held = true;
    if (st.view.len != 32) { PyErr_SetString(PyExc_TypeError, "interner Fehler: Zufallszustand muss 32 Byte haben"); return false; }
    std::memcpy(r->s, st.view.buf, 32);
    return true;
}

bool warn_ctx(const sl_ctx& cx) {
    for (int i = 0; i < cx.n_warn; i++)
        if (py_warn(cx.warn[i]) < 0) return false;
    return true;
}

// sharpe_delta(ra, rb, day, par, out, aux, info): par 8 wie R C_sharpe_delta, out 9, aux 4, info 4 (block, fertig, code, flags)
PyObject* r_sharpe_delta(PyObject*, PyObject* args) {
    PyObject *ora, *orb, *oday, *opar, *oout, *oaux, *oinf;
    const char* fn = "sharpe_delta";
    if (!PyArg_ParseTuple(args, "OOOOOOO:sharpe_delta", &ora, &orb, &oday, &opar, &oout, &oaux, &oinf)) return nullptr;
    ext::Buf ra, rb, day, par, out, aux, inf;
    if (!ext::get(ora, ra, 'd', false, fn, "ra") || !ext::get(orb, rb, 'd', false, fn, "rb", ra.n) ||
        !ext::get(oday, day, 'd', false, fn, "day") || !ext::get(opar, par, 'd', false, fn, "par", 8) ||
        !ext::get(oout, out, 'd', true, fn, "out", 9) || !ext::get(oaux, aux, 'd', true, fn, "aux", 4) ||
        !ext::get(oinf, inf, 'd', true, fn, "info", 4)) return nullptr;
    const double* q = par.d();
    bool ok = true;
    double blk = 0.0;
    int fertig = 0, code = 0, flags = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            // ganzzahlige Steuerwerte erst nach der Bereichspruefung des Kerns umwandeln (falsch: interner Fehler)
            const int method = simlev::por_par_int_(fn, "par[1]", q[1], 0, 1);
            const int stud = simlev::por_par_int_(fn, "par[2]", q[2], 0, 1);
            const int kern = simlev::por_par_int_(fn, "par[3]", q[3], 1, 2);
            const int prew = simlev::por_par_int_(fn, "par[4]", q[4], 0, 1);
            const int regel = simlev::por_par_int_(fn, "par[6]", q[6], 0, 1);
            const int ident = simlev::por_par_int_(fn, "par[7]", q[7], 0, 1);
            ok = simlev::sharpe_delta((int64_t) ra.n, ra.d(), (int64_t) rb.n, rb.d(), (int64_t) day.n, day.d(), q[0],
                                      method, stud, kern, prew, q[5], regel, ident, (int64_t) out.n, out.d(),
                                      (int64_t) aux.n, aux.d(), &blk, &fertig, &code, &flags, &cx);
        })) return nullptr;
    if (!ok) { PyErr_SetString(PyExc_ValueError, "interner Fehler: sharpe_delta"); return nullptr; }
    inf.d()[0] = blk; inf.d()[1] = fertig; inf.d()[2] = code; inf.d()[3] = flags;
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// sharpe_boot(state, ra, rb, par, out): par 8 wie R C_sharpe_boot, out 10 (9 Werte, n_bad)
PyObject* r_sharpe_boot(PyObject*, PyObject* args) {
    PyObject *os, *ora, *orb, *opar, *oout;
    const char* fn = "sharpe_boot";
    if (!PyArg_ParseTuple(args, "OOOOO:sharpe_boot", &os, &ora, &orb, &opar, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf ra, rb, par, out;
    if (!get_state(os, S, &r) || !ext::get(ora, ra, 'd', false, fn, "ra") || !ext::get(orb, rb, 'd', false, fn, "rb", ra.n) ||
        !ext::get(opar, par, 'd', false, fn, "par", 8) || !ext::get(oout, out, 'd', true, fn, "out", 10)) return nullptr;
    const double* q = par.d();
    if (!(q[2] >= 0)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: sharpe_boot B"); return nullptr; }
    bool ok = true;
    int64_t nbad = 0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            // ganzzahlige Steuerwerte erst nach der Bereichspruefung des Kerns umwandeln (falsch: interner Fehler)
            const int stud = simlev::por_par_int_(fn, "par[0]", q[0], 0, 1);
            const int regel = simlev::por_par_int_(fn, "par[3]", q[3], 0, 1);
            const int64_t B = simlev::ueb_par_i64_(fn, "par[2]", q[2], 0, 9007199254740992.0);
            ok = simlev::sharpe_boot((int64_t) ra.n, ra.d(), (int64_t) rb.n, rb.d(), stud, q[1], B, (int64_t) par.n - 4,
                                     q + 4, regel, &r, (int64_t) out.n, out.d(), &nbad, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: sharpe_boot%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    out.d()[9] = (double) nbad;
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

// reality_check(state, R, T, K, b, par, fbar, out): R spaltenweise T x K, par (block oder NaN, B), out 6 (p 4, best, block)
PyObject* r_reality_check(PyObject*, PyObject* args) {
    PyObject *os, *oR, *ob, *opar, *ofb, *oout;
    Py_ssize_t T;
    int K;
    const char* fn = "reality_check";
    if (!PyArg_ParseTuple(args, "OOniOOOO:reality_check", &os, &oR, &T, &K, &ob, &opar, &ofb, &oout)) return nullptr;
    State S;
    sl_rng r;
    ext::Buf R, b, par, fb, out;
    if (!get_state(os, S, &r) || !ext::get(oR, R, 'd', false, fn, "R") || !mat_dims(R, T, K, fn, "R") ||
        !ext::get(ob, b, 'd', false, fn, "b", T) || !ext::get(opar, par, 'd', false, fn, "par", 2) ||
        !ext::get(ofb, fb, 'd', true, fn, "fbar", K) || !ext::get(oout, out, 'd', true, fn, "out", 6)) return nullptr;
    if (!(par.d()[1] >= 0)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: reality_check B"); return nullptr; }
    bool ok = true;
    int32_t best = 0;
    double blk = 0.0;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] {
            const int64_t B = simlev::ueb_par_i64_(fn, "par[1]", par.d()[1], 0, 9007199254740992.0);
            ok = simlev::reality_check(T, K, (int64_t) R.n, R.d(), (int64_t) b.n, b.d(), par.d()[0], B, &r, fb.d(),
                                       out.d(), &best, &blk, &cx);
        }, false)) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "interner Fehler: reality_check%s%s", cx.msg[0] ? ": " : "", cx.msg); return nullptr; }
    out.d()[4] = best; out.d()[5] = blk;
    std::memcpy(S.view.buf, r.s, 32);
    if (!warn_ctx(cx)) return nullptr;
    Py_RETURN_NONE;
}

}  // namespace

#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include <stdint.h>
#include <string.h>

#include "core/slc_ueb_ana.h"

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, w, len, what) hull_buf((o), (v), (w), 1, "B?", (len), (what), 0)
#define IBUF(o, v, w, len, what) hull_buf((o), (v), (w), 4, "il", (len), (what), 0)
#define LBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "qlL", (len), (what), 0)

/* slc_ana_period_returns(R (N x n, Spalte je Zeile), n, last int64 (G), out (N x G)) */
static PyObject *slc_ana_period_returns(PyObject *self, PyObject *args)
{
    PyObject *R, *l, *o;
    long long n;
    int st, r;
    Py_buffer vR = {}, vl = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLOO", &R, &n, &l, &o)) return NULL;
    if (DBUF(R, &vR, 0, -1, "R") < 0) return NULL;
    r = LBUF(l, &vl, 0, -1, "last");
    if (r == 0 && (n < 0 || (n > 0 && (vR.len / 8) % n != 0))) {
        PyErr_SetString(PyExc_TypeError, "interner Fehler: R hat die falsche Laenge"); r = -1;
    }
    const Py_ssize_t N = n > 0 ? (vR.len / 8) / n : 0, G = vl.len / 8;
    if (r == 0) r = DBUF(o, &vo, 1, N * G, "out");
    if (r < 0) { rel(&vR); rel(&vl); rel(&vo); return NULL; }
    ctx_init(&cx);
    st = sl_ana_period_returns(&cx, n, N, (int64_t) (vR.len / 8), (const double *) vR.buf, G, (const int64_t *) vl.buf,
                               (int64_t) (vo.len / 8), (double *) vo.buf);
    rel(&vR); rel(&vl); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF
#undef BBUF
#undef IBUF
#undef LBUF

#define PY_SSIZE_T_CLEAN

#include "core/slc_ueb_bst.h"

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)
#define BBUF(o, v, len, what) hull_buf((o), (v), 1, 1, "B?", (len), (what), 0)

/* slc_bst_richtung(metric, regel = 0) -> 1 (kleiner ist besser), 0 oder seit 1.7.0 mit regel 1 auch 2 (neutral) */
static PyObject *slc_bst_richtung(PyObject *self, PyObject *args)
{
    const char *m;
    int regel = 0;
    (void) self;
    if (!PyArg_ParseTuple(args, "s|i", &m, &regel)) return NULL;
    return PyLong_FromLong(sl_bst_richtung(m, regel));
}

}  /* extern "C" */

#undef DBUF
#undef BBUF

#define PY_SSIZE_T_CLEAN

#include "core/slc_ueb_ps.h"

extern "C" {

#define DBUF(o, v, w, len, what) hull_buf((o), (v), (w), 8, "d", (len), (what), 0)

/* Zufallszustand (32 Byte, beschreibbar) lesen; zurueckgeschrieben nur bei Erfolg */
static int ps_state(PyObject *o, Py_buffer *v, sl_rng *r)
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

/* slc_ps_levels(lower, upper, step, n, kind, integer, typ, out | None) -> (nout, rint) */
static PyObject *slc_ps_levels(PyObject *self, PyObject *args)
{
    PyObject *o;
    double lo, hi, sp;
    long long n;
    int kind, integer, typ, rint = 0, st;
    int64_t cnt = 0;
    Py_buffer vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "dddLiiiO", &lo, &hi, &sp, &n, &kind, &integer, &typ, &o)) return NULL;
    if (hull_buf(o, &vo, 1, 8, "d", -1, "out", 1) < 0) return NULL;
    if (o != Py_None) cnt = (int64_t) (vo.len / 8);
    ctx_init(&cx);
    st = sl_ps_levels(&cx, lo, hi, sp, (int64_t) n, kind, integer, typ, 0, (int64_t) (vo.len / 8),
                      o == Py_None ? NULL : (double *) vo.buf, &cnt, &rint);
    rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    return Py_BuildValue("(Li)", (long long) cnt, rint);
}

/* slc_ps_map(u, kind, L, lower, upper, integer, out) */
static PyObject *slc_ps_map(PyObject *self, PyObject *args)
{
    PyObject *u, *o;
    long long L;
    double lo, hi;
    int kind, integer, st;
    Py_buffer vu = {}, vo = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OiLddiO", &u, &kind, &L, &lo, &hi, &integer, &o)) return NULL;
    if (DBUF(u, &vu, 0, -1, "u") < 0) return NULL;
    const Py_ssize_t m = vu.len / 8;
    if (DBUF(o, &vo, 1, m, "out") < 0) { rel(&vu); return NULL; }
    ctx_init(&cx);
    /* Regel 1 seit 1.7.0: ganzzahlige Dimensionen gleichmäßig */
    st = sl_ps_map(&cx, (int64_t) m, (const double *) vu.buf, kind, (int64_t) L, lo, hi, integer, 1, (double *) vo.buf);
    rel(&vu); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_lhs(state, m, p, lhs, U (p, m)) */
static PyObject *slc_ps_lhs(PyObject *self, PyObject *args)
{
    PyObject *s, *o;
    long long m;
    int p, lhs, st;
    Py_buffer vs = {}, vo = {};
    sl_rng r;
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLipO", &s, &m, &p, &lhs, &o)) return NULL;
    long long mp = 0;
    if (m < 0 || p < 0 || __builtin_mul_overflow(m, (long long) p, &mp) || mp > PY_SSIZE_T_MAX) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_lhs: Abmessungen"); return NULL;
    }
    if (ps_state(s, &vs, &r) < 0) return NULL;
    if (DBUF(o, &vo, 1, (Py_ssize_t) mp, "U") < 0) { rel(&vs); return NULL; }
    ctx_init(&cx);
    st = sl_ps_lhs(&cx, &r, (int64_t) m, p, lhs, (int64_t) (vo.len / 8), (double *) vo.buf);
    if (st == SL_OK) memcpy(vs.buf, r.s, 32);
    rel(&vs); rel(&vo);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_nb_grid(L int32 (d, n), nl int64 (d), radius, ptr int64 (n + 1), idx int32 | None) */
static PyObject *slc_ps_nb_grid(PyObject *self, PyObject *args)
{
    PyObject *L, *nl, *ptr, *idx;
    double radius;
    long long n;
    int d, st;
    Py_buffer vl = {}, vn = {}, vp = {}, vi = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLiOdOO", &L, &n, &d, &nl, &radius, &ptr, &idx)) return NULL;
    long long nd = 0;
    if (n < 0 || d < 1 || __builtin_mul_overflow(n, (long long) d, &nd) || nd > PY_SSIZE_T_MAX || n >= PY_SSIZE_T_MAX) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_nb_grid: Abmessungen"); return NULL;
    }
    if (hull_buf(L, &vl, 0, 4, "il", (Py_ssize_t) nd, "L", 0) < 0) return NULL;
    if (hull_buf(nl, &vn, 0, 8, "lq", d, "nl", 0) < 0) { rel(&vl); return NULL; }
    if (hull_buf(ptr, &vp, 1, 8, "lq", (Py_ssize_t) n + 1, "ptr", 0) < 0) { rel(&vl); rel(&vn); return NULL; }
    if (hull_buf(idx, &vi, 1, 4, "il", -1, "idx", 1) < 0) { rel(&vl); rel(&vn); rel(&vp); return NULL; }
    ctx_init(&cx);
    st = sl_ps_neighbours_grid(&cx, (int64_t) n, d, (int64_t) (vl.len / 4), (const int32_t *) vl.buf,
                               (int64_t) (vn.len / 8), (const int64_t *) vn.buf, radius, (int64_t) (vp.len / 8),
                               (int64_t *) vp.buf, (int64_t) (vi.len / 4), idx == Py_None ? NULL : (int32_t *) vi.buf);
    rel(&vl); rel(&vn); rel(&vp); rel(&vi);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

/* slc_ps_nb_knn(X float64 (p, n), k, idx int32 (n * min(k, n))) */
static PyObject *slc_ps_nb_knn(PyObject *self, PyObject *args)
{
    PyObject *X, *idx;
    double k;
    long long n;
    int p, st;
    Py_buffer vx = {}, vi = {};
    sl_ctx cx;
    (void) self;
    if (!PyArg_ParseTuple(args, "OLidO", &X, &n, &p, &k, &idx)) return NULL;
    if (n < 0 || p < 1 || !(k >= 1)) { PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_nb_knn: Abmessungen"); return NULL; }
    const long long kk = k < (double) n ? (long long) k : n;
    long long np_ = 0, nk = 0;
    if (__builtin_mul_overflow(n, (long long) p, &np_) || __builtin_mul_overflow(n, kk, &nk) || np_ > PY_SSIZE_T_MAX ||
        nk > PY_SSIZE_T_MAX) {
        PyErr_SetString(PyExc_ValueError, "interner Fehler: ps_nb_knn: Abmessungen"); return NULL;
    }
    if (DBUF(X, &vx, 0, (Py_ssize_t) np_, "X") < 0) return NULL;
    if (hull_buf(idx, &vi, 1, 4, "il", (Py_ssize_t) nk, "idx", 0) < 0) { rel(&vx); return NULL; }
    ctx_init(&cx);
    st = sl_ps_neighbours_knn(&cx, (int64_t) n, p, (int64_t) (vx.len / 8), (const double *) vx.buf, k,
                              (int64_t) (vi.len / 4), (int32_t *) vi.buf);
    rel(&vx); rel(&vi);
    if (finish(&cx, st) < 0) return NULL;
    Py_RETURN_NONE;
}

}  /* extern "C" */

#undef DBUF

extern "C" {

PyMethodDef simlev_ext_ueb_methods[] = {
    {"wf_windows", r_wf_windows, METH_VARARGS, "wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl): Fenster von overfit_walk_forward"},
    {"wf_series", r_wf_series, METH_VARARGS, "wf_series(R, n, N, day, rows, sel, val, trow, series, out): Reihen von overfit_walk_forward"},
    {"pbo_cscv", r_pbo_cscv, METH_VARARGS, "pbo_cscv(B, T, combos, half, metric, S, N, lam, isb, oosb, oosm)"},
    {"sharpe_delta", r_sharpe_delta, METH_VARARGS, "sharpe_delta(ra, rb, day, par, out, aux, info): sharpe_test bis vor die Ziehungen"},
    {"sharpe_boot", r_sharpe_boot, METH_VARARGS, "sharpe_boot(state, ra, rb, par, out): Wiederholungen von sharpe_test"},
    {"reality_check", r_reality_check, METH_VARARGS, "reality_check(state, R, T, K, b, par, fbar, out): overfit_reality_check"},
    {"slc_ana_period_returns", slc_ana_period_returns, METH_VARARGS, "slc_ana_period_returns(R, n, last, out)"},
    {"slc_bst_richtung", slc_bst_richtung, METH_VARARGS, "slc_bst_richtung(metric) -> 1 = kleiner ist besser"},
    {"slc_ps_levels", slc_ps_levels, METH_VARARGS, "slc_ps_levels(lower, upper, step, n, kind, integer, typ, out) -> (nout, rint)"},
    {"slc_ps_map", slc_ps_map, METH_VARARGS, "slc_ps_map(u, kind, L, lower, upper, integer, out)"},
    {"slc_ps_lhs", slc_ps_lhs, METH_VARARGS, "slc_ps_lhs(state, m, p, lhs, U)"},
    {"slc_ps_nb_grid", slc_ps_nb_grid, METH_VARARGS, "slc_ps_nb_grid(L, n, d, nl, radius, ptr, idx)"},
    {"slc_ps_nb_knn", slc_ps_nb_knn, METH_VARARGS, "slc_ps_nb_knn(X, n, p, k, idx)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

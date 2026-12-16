/* python/src/_ext_reg.cpp -- Hüllen des Bereichs REG im Modul simlev._ext (Methodentabelle simlev_ext_reg_methods am Ende, zusammengeführt in _ext.cpp). */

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

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)

PyObject* r_hmm_em(PyObject*, PyObject* args) {
    PyObject *oX, *omu, *oS, *oA, *op0, *orid, *of, *osm, *olb;
    Py_ssize_t Tn;
    int d, k, n_iter;
    double tol;
    const char* fn = "hmm_em";
    if (!PyArg_ParseTuple(args, "OniiOOOOidOOOO:hmm_em", &oX, &Tn, &d, &k, &omu, &oS, &oA, &op0, &n_iter, &tol, &orid,
                          &of, &osm, &olb)) return nullptr;
    if (Tn < 1 || d < 1 || k < 1) {
        PyErr_Format(PyExc_ValueError, "%s: ungueltige Abmessungen.", fn);
        return nullptr;
    }
    ext::Buf X, mu, S, A, p0, rid, f, sm, lb;
    const Py_ssize_t TK = (Py_ssize_t) Tn * k;
    if (!ext::get(oX, X, 'd', false, fn, "X", (Py_ssize_t) Tn * d) ||
        !ext::get(omu, mu, 'd', true, fn, "mu", (Py_ssize_t) k * d) ||
        !ext::get(oS, S, 'd', true, fn, "S", (Py_ssize_t) d * d * k) ||
        !ext::get(oA, A, 'd', true, fn, "A", (Py_ssize_t) k * k) || !ext::get(op0, p0, 'd', true, fn, "p0", k) ||
        !ext::get(orid, rid, 'd', false, fn, "ridge", (Py_ssize_t) d * d) ||
        !ext::get(of, f, 'd', true, fn, "filtered", TK) || !ext::get(osm, sm, 'd', true, fn, "smoothed", TK) ||
        !ext::get(olb, lb, 'd', true, fn, "lB", TK)) return nullptr;
    int st = 0, iter = 0, abbruch = 0;
    double ll = 0.0;
    if (!ext::run([&] {
            st = simlev::hmm_em((int64_t) Tn, d, k, (int64_t) X.n, X.d(), (int64_t) mu.n, mu.d(), (int64_t) S.n, S.d(),
                                (int64_t) A.n, A.d(), (int64_t) p0.n, p0.d(), n_iter, tol, (int64_t) rid.n, rid.d(),
                                &ll, (int64_t) f.n, f.d(), (int64_t) sm.n, sm.d(), (int64_t) lb.n, lb.d(), &iter,
                                &abbruch);
        }, false)) return nullptr;                       // mit GIL: Abbruchpruefung je Iteration
    return Py_BuildValue("(idii)", st, ll, iter, abbruch);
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

}  // namespace

extern "C" {

PyMethodDef simlev_ext_reg_methods[] = {
    {"hmm_em", r_hmm_em, METH_VARARGS,
     "hmm_em(X, Tn, d, k, mu, S, A, p0, n_iter, tol, ridge, filtered, smoothed, lB) -> (status, ll, iter)"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

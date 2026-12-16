/* python/src/_ext_reg.cpp -- Hüllen des Bereichs REG im Modul simlev._ext (Methodentabelle simlev_ext_reg_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_por_research.h mit allen Research-Koepfen: die hier nicht gerufenen statischen Kerne bleiben ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_por_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_reg_research.h), je Rechenart bzw. Unterform
// eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _reg_regimes.py und
// _reg_dependence.py)
// ---------------------------------------------------------------------------

namespace {

// reg_regime_pick(x, T, m, nd, art, spalte, lag, out): Auswahl von regime_states (op 43): x = (M (T x m), Enden (T),
// Tage (nd)), art 0 Spalte / 1 max.col, spalte, lag -> out nd + 1 (Werte, Merker Treffer; regime_pick)
PyObject* py_reg_regime_pick(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, m, nd, art, spalte, lag;
    if (!PyArg_ParseTuple(args, "OddddddO:reg_regime_pick", &ox, &T, &m, &nd, &art, &spalte, &lag,
                          &oout)) return nullptr;
    const double par[6] = {T, m, nd, art, spalte, lag};
    return ext::rv_call("reg_regime_pick", 43, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_43(nx, x, 6, par, nout, out, nullptr);
    });
}

// reg_hmm_mindest(T, d, k, out): Mindestzahl der Perioden von regime_hmm (op 44 Form 1): T, d Spalten, k Zustaende ->
// out 3 (Mindestzahl, Zahl der Parameter, Merker weniger als 10 Datenwerte je Parameter; hmm_mindest)
PyObject* py_reg_hmm_mindest(PyObject*, PyObject* args) {
    PyObject* oout;
    double T, d, k;
    if (!PyArg_ParseTuple(args, "dddO:reg_hmm_mindest", &T, &d, &k, &oout)) return nullptr;
    const double par[4] = {1, T, d, k};
    return ext::rv_call("reg_hmm_mindest", 44, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_op_44(0, nullptr, 4, par, nout, out, nullptr);
    });
}

// reg_hmm_prep(x, T, d, ppy, out): ridge und Fenster von regime_hmm (op 44): x = X (T x d), ppy -> out d d + 1 bzw. d d
// + 3 (ridge, Fenster, loglik und BIC des Modells mit einem Zustand; hmm_prep)
PyObject* py_reg_hmm_prep(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, d, ppy;
    if (!PyArg_ParseTuple(args, "OdddO:reg_hmm_prep", &ox, &T, &d, &ppy, &oout)) return nullptr;
    const double par[3] = {T, d, ppy};
    return ext::rv_call("reg_hmm_prep", 44, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_44(nx, x, 3, par, nout, out, nullptr);
    });
}

// reg_hmm_order(x, T, d, k, ppy, ll, out): Ordnung der Zustaende und Kennzahlen von regime_hmm (op 45): x = (mu (k x
// d), S (d x d x k), A (k x k), p0 (k), smoothed (T x k)), ppy, ll -> out k + k k + 2 k d + 3 k + 1 (hmm_order)
PyObject* py_reg_hmm_order(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, d, k, ppy, ll;
    if (!PyArg_ParseTuple(args, "OdddddO:reg_hmm_order", &ox, &T, &d, &k, &ppy, &ll, &oout)) return nullptr;
    const double par[5] = {T, d, k, ppy, ll};
    return ext::rv_call("reg_hmm_order", 45, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_45(nx, x, 5, par, nout, out, nullptr);
    });
}

// reg_hmm_init(x, T, d, k, win, art, out): Startwert des HMM (op 47): x = (X (T x d), Klassen (T, nur art 0), ridge (d
// x d)), win, art 0 Klassen / 1 Rang -> out k d + d d k + k k + 1 (hmm_init)
PyObject* py_reg_hmm_init(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, d, k, win, art;
    if (!PyArg_ParseTuple(args, "OdddddO:reg_hmm_init", &ox, &T, &d, &k, &win, &art, &oout)) return nullptr;
    const double par[5] = {T, d, k, win, art};
    return ext::rv_call("reg_hmm_init", 47, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_47(nx, x, 5, par, nout, out, nullptr);
    });
}

// reg_runs(x, min_run, out): Laeufe von TRUE mit Laenge >= min_run wie rle (op 58 Art 7) -> out 1 + 3 nx (Zahl m,
// Anfaenge, Enden, Laengen)
PyObject* py_reg_runs(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double min_run;
    if (!PyArg_ParseTuple(args, "OdO:reg_runs", &ox, &min_run, &oout)) return nullptr;
    const double par[2] = {7, min_run};
    return ext::rv_call("reg_runs", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_7(nx, x, 2, par, nout, out);
    });
}

// reg_viterbi(x, T, k, out): Viterbi-Pfad aus lB, log(A), log(p0) (op 58 Art 9): x = (lB (T x k), A (k x k), p0 (k)) ->
// out T + 1 (Pfad, Merker NA/NaN)
PyObject* py_reg_viterbi(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, k;
    if (!PyArg_ParseTuple(args, "OddO:reg_viterbi", &ox, &T, &k, &oout)) return nullptr;
    const double par[3] = {9, T, k};
    return ext::rv_call("reg_viterbi", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_9(nx, x, 3, par, nout, out);
    });
}

// reg_which_max(x, out): which.max (op 58 Art 10; 1-basiert, 0 = kein Wert) -> out 1
PyObject* py_reg_which_max(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:reg_which_max", &ox, &oout)) return nullptr;
    const double par[1] = {10};
    return ext::rv_call("reg_which_max", 58, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dep_10(nx, x, 1, par, nout, out);
    });
}

}  // namespace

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
// (Abbruchpruefung je Wiederholung). Warnungen des Kontexts nach der Rechnung (py_warn).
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
    {"reg_regime_pick", py_reg_regime_pick, METH_VARARGS, "reg_regime_pick(x, T, m, nd, art, spalte, lag, out): op 43"},
    {"reg_hmm_mindest", py_reg_hmm_mindest, METH_VARARGS, "reg_hmm_mindest(T, d, k, out): op 44 Form 1"},
    {"reg_hmm_prep", py_reg_hmm_prep, METH_VARARGS, "reg_hmm_prep(x, T, d, ppy, out): op 44 Form 0"},
    {"reg_hmm_order", py_reg_hmm_order, METH_VARARGS, "reg_hmm_order(x, T, d, k, ppy, ll, out): op 45"},
    {"reg_hmm_init", py_reg_hmm_init, METH_VARARGS, "reg_hmm_init(x, T, d, k, win, art, out): op 47"},
    {"reg_runs", py_reg_runs, METH_VARARGS, "reg_runs(x, min_run, out): op 58 Art 7"},
    {"reg_viterbi", py_reg_viterbi, METH_VARARGS, "reg_viterbi(x, T, k, out): op 58 Art 9"},
    {"reg_which_max", py_reg_which_max, METH_VARARGS, "reg_which_max(x, out): op 58 Art 10"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

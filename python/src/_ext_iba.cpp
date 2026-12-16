/* python/src/_ext_iba.cpp -- Hüllen des Bereichs IBA im Modul simlev._ext (Methodentabelle simlev_ext_iba_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
#include "core/slk_iba_verteiler.h"
#include "_ext_slc_hull.h"   // py_warn (seit 1.7.0)

namespace {

// wf_windows(R, n, N, day, cols, nb_ptr, nb_idx, par, rows, sel, val, tl) -> (nw, n_flat, n_val, code, wo) (seit 1.7.0):
// cols int32 N, nb_ptr double (nres + 1) und nb_idx int32 oder None, par 10 (train, test, step, anchored, metric, corr,
// nres, tol, regel, art); rows None: nur zaehlen, sonst rows int32 nw x 3, sel int32 nw, val nw x 8, tl int32 N mit
// nw = Laenge von sel (Platz); mit Abbruchpruefung (GIL gehalten)

// Hilfskerne seit 1.6.5 (simlev::research_vec): op, x, par, out (out vom Aufrufer, Laenge = Ergebnislaenge)
PyObject* r_research_vec(PyObject*, PyObject* args) {
    PyObject *ox, *op_, *oout;
    int op;
    const char* fn = "research_vec";
    if (!PyArg_ParseTuple(args, "iOOO:research_vec", &op, &ox, &op_, &oout)) return nullptr;
    ext::Buf x, par, out;
    if (!ext::get(ox, x, 'd', false, fn, "x") || !ext::get(op_, par, 'd', false, fn, "par") ||
        !ext::get(oout, out, 'd', true, fn, "out")) return nullptr;
    bool ok = true;
    sl_ctx cx;
    sl_ctx_init(&cx);
    if (!ext::run([&] { ok = simlev::research_vec(op, x.n, x.d(), par.n, par.d(), out.n, out.d(), &cx); })) return nullptr;
    if (!ok) { PyErr_Format(PyExc_ValueError, "research_vec: Abmessungen passen nicht (op %d)", op); return nullptr; }
    // seit 1.7.0: Warnungen der Verteilungsbausteine wie finish in _ext_slc_hull.h
    for (int i = 0; i < cx.n_warn; i++)
        if (py_warn(cx.warn[i]) < 0) return nullptr;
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

}  // namespace

extern "C" {

PyMethodDef simlev_ext_iba_methods[] = {
    {"research_vec", r_research_vec, METH_VARARGS, "research_vec(op, x, par, out): Hilfskerne seit 1.6.5"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

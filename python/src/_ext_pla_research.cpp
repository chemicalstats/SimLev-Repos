/* python/src/_ext_pla_research.cpp -- Hüllen der Rechenarten des Bereichs PLA im Modul simlev._ext
 * (Methodentabelle simlev_ext_pla_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_pla.cpp, damit die Einheit der Zielplanung (goal_dp, goal_forward) unverändert bleibt. */

#include "_ext_common.h"
/* slk_pla_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus den
 * eingebundenen Koepfen) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_pla_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_pla_research.h), je Rechenart eine Funktion mit
// benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _pla_planning.py und
// _pla_sensitivity.py)
// ---------------------------------------------------------------------------

namespace {

// pla_goal_grid(x, S, K, start, goal, n_grid, regel, h, out): Raster von planning_goal (op 46): x = (R (S x K),
// Zahlungen (h)), regel 0 (Obergrenze), h Zahl der Zahlungen -> out 3 + n_grid + 2 + K + 1 (goal_grid)
PyObject* py_pla_goal_grid(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double S, K, start, goal, n_grid, regel, h;
    if (!PyArg_ParseTuple(args, "OdddddddO:pla_goal_grid", &ox, &S, &K, &start, &goal, &n_grid,
                          &regel, &h, &oout)) return nullptr;
    const double par[7] = {S, K, start, goal, n_grid, regel, h};
    return ext::rv_call("pla_goal_grid", 46, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_46(nx, x, 7, par, nout, out, nullptr);
    });
}

// pla_goal_keep(x, n, goal, start_value, out): gezeichnete Gitterwerte von .goal_keep (op 55 Art 13): x = Gitter (n) ->
// out n (1 gezeichnet, 0 nicht)
PyObject* py_pla_goal_keep(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, goal, start_value;
    if (!PyArg_ParseTuple(args, "OdddO:pla_goal_keep", &ox, &n, &goal, &start_value, &oout)) return nullptr;
    const double par[4] = {13, n, goal, start_value};
    return ext::rv_call("pla_goal_keep", 55, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_dash_13(nx, x, 4, par, nout, out);
    });
}

// pla_ls_dca_end(x, A, m, naeherung, out): Stueckzahl konstant und DCA-Ende von planning_lumpsum_vs_dca (op 61 Art 9):
// x = (worth, Kurse) je Anlage (m Zeilen), Startwerte (4 je Anlage), DCA-Ende (3), naeherung 1 erzwingt die Naeherung
// -> out 2
PyObject* py_pla_ls_dca_end(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double A, m, naeherung;
    if (!PyArg_ParseTuple(args, "OdddO:pla_ls_dca_end", &ox, &A, &m, &naeherung, &oout)) return nullptr;
    const double par[4] = {9, A, m, naeherung};
    return ext::rv_call("pla_ls_dca_end", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_9(nx, x, 4, par, nout, out);
    });
}

// pla_ratio(x, minus_1, out): a / b bzw. a / b - 1 von planning_lumpsum_vs_dca (op 61 Art 10): x = (a, b), minus_1 0/1
// -> out nx / 2
PyObject* py_pla_ratio(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double minus_1;
    if (!PyArg_ParseTuple(args, "OdO:pla_ratio", &ox, &minus_1, &oout)) return nullptr;
    const double par[2] = {10, minus_1};
    return ext::rv_call("pla_ratio", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_10(nx, x, 2, par, nout, out);
    });
}

// pla_ls_start_dates(x, n, A, last_ok, out): Starttermine von planning_lumpsum_vs_dca (op 61 Art 13): x = (Tage (n),
// Kurse (n x A)), last_ok letzter erlaubter Start -> out 1 + 2 n (Zahl m, Monatserste, erste Handelstage)
PyObject* py_pla_ls_start_dates(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, A, last_ok;
    if (!PyArg_ParseTuple(args, "OdddO:pla_ls_start_dates", &ox, &n, &A, &last_ok, &oout)) return nullptr;
    const double par[4] = {13, n, A, last_ok};
    return ext::rv_call("pla_ls_start_dates", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_13(nx, x, 4, par, nout, out);
    });
}

// pla_ls_open_interest(x, n, cash_rate, M, out): Zinsen der offenen Raten von planning_lumpsum_vs_dca (op 61 Art 12): x
// = (amount, rate, invested (n), Tage (n)), cash_rate in Prozent, M Zahl der Raten -> out 1
PyObject* py_pla_ls_open_interest(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, cash_rate, M;
    if (!PyArg_ParseTuple(args, "OdddO:pla_ls_open_interest", &ox, &n, &cash_rate, &M, &oout)) return nullptr;
    const double par[4] = {12, n, cash_rate, M};
    return ext::rv_call("pla_ls_open_interest", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_12(nx, x, 4, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_pla_research_methods[] = {
    {"pla_goal_grid", py_pla_goal_grid, METH_VARARGS, "pla_goal_grid(x, S, K, start, goal, n_grid, regel, h, out): op 46"},
    {"pla_goal_keep", py_pla_goal_keep, METH_VARARGS, "pla_goal_keep(x, n, goal, start_value, out): op 55 Art 13"},
    {"pla_ls_dca_end", py_pla_ls_dca_end, METH_VARARGS, "pla_ls_dca_end(x, A, m, naeherung, out): op 61 Art 9"},
    {"pla_ratio", py_pla_ratio, METH_VARARGS, "pla_ratio(x, minus_1, out): op 61 Art 10"},
    {"pla_ls_start_dates", py_pla_ls_start_dates, METH_VARARGS, "pla_ls_start_dates(x, n, A, last_ok, out): op 61 Art 13"},
    {"pla_ls_open_interest", py_pla_ls_open_interest, METH_VARARGS, "pla_ls_open_interest(x, n, cash_rate, M, out): op 61 Art 12"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

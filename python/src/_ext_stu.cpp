/* python/src/_ext_stu.cpp -- Hüllen des Bereichs STU im Modul simlev._ext (Methodentabelle simlev_ext_stu_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_stu_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_stu_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_stu_research.h), je Rechenart eine Funktion
// mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _stu_bootstrap.py und
// _stu_sensitivity.py)
// ---------------------------------------------------------------------------

namespace {

// stu_study_dq(x, nd, nb, ns, out): Kennzahlen von bootstrap_study_metrics (op 56 Art 3): x = (Drawdowns (nd), Kaeufe
// (nb), Verkaeufe (ns)) -> out 4 (Drawdown-Quantile 0,5 und 0,9, Kaeufe plus Verkaeufe, Merker NA/NaN)
PyObject* py_stu_study_dq(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nd, nb, ns;
    if (!PyArg_ParseTuple(args, "OdddO:stu_study_dq", &ox, &nd, &nb, &ns, &oout)) return nullptr;
    const double par[4] = {3, nd, nb, ns};
    return ext::rv_call("stu_study_dq", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_3(nx, x, 4, par, nout, out);
    });
}

// stu_rate_level(x, m, out): Niveau einer Rate in Prozent p. a. ueber Kalendertage (op 56 Art 4): x = (Rate (m), Tage
// (m + 1)) -> out m + 1
PyObject* py_stu_rate_level(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double m;
    if (!PyArg_ParseTuple(args, "OdO:stu_rate_level", &ox, &m, &oout)) return nullptr;
    const double par[2] = {4, m};
    return ext::rv_call("stu_rate_level", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_4(nx, x, 2, par, nout, out);
    });
}

// stu_lev_best(x, tol, out): bester Hebel (op 61 Art 7): which.max (1-basiert, 0 = kein Wert) und Merker Gleichstand
// (sl_near_eq3 mit tol) -> out 2
PyObject* py_stu_lev_best(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double tol;
    if (!PyArg_ParseTuple(args, "OdO:stu_lev_best", &ox, &tol, &oout)) return nullptr;
    const double par[2] = {7, tol};
    return ext::rv_call("stu_lev_best", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_7(nx, x, 2, par, nout, out);
    });
}

// stu_lev_series(x, out): Hebelreihe (op 61 Art 8): Werte <= 0 als SL_LEV_MIN -> out nx + 1 (Reihe, Merker NA ohne Wert
// <= 0) bzw. nx + 2 (dazu Merker Knock-out)
PyObject* py_stu_lev_series(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:stu_lev_series", &ox, &oout)) return nullptr;
    const double par[1] = {8};
    return ext::rv_call("stu_lev_series", 61, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_ofps_8(nx, x, 1, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_stu_methods[] = {
    {"stu_study_dq", py_stu_study_dq, METH_VARARGS, "stu_study_dq(x, nd, nb, ns, out): op 56 Art 3"},
    {"stu_rate_level", py_stu_rate_level, METH_VARARGS, "stu_rate_level(x, m, out): op 56 Art 4"},
    {"stu_lev_best", py_stu_lev_best, METH_VARARGS, "stu_lev_best(x, tol, out): op 61 Art 7"},
    {"stu_lev_series", py_stu_lev_series, METH_VARARGS, "stu_lev_series(x, out): op 61 Art 8"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

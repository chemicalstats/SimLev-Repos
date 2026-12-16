/* python/src/_ext_iau.cpp -- Hüllen des Bereichs IAU im Modul simlev._ext (Methodentabelle simlev_ext_iau_methods am Ende, zusammengeführt in _ext.cpp). */

#include "_ext_common.h"
/* slk_iau_research.h nur fuer die Rechenart des Bereichs: die uebrigen statischen Kerne (auch aus
 * slk_gnu_research.h) bleiben hier ungenutzt (ohne Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_iau_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_iau_research.h), je Rechenart bzw.
// Unterform eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in
// _iau_svg.py)
// ---------------------------------------------------------------------------

namespace {

// iau_r_pretty(lo, hi, n, min_n, out): Achsenteilung wie R's pretty (op 65 Art 0): lo, hi, n, min_n -> out (Status,
// Zahl der Einheiten, Zahl der Marken, Marken; mindestens 3)
PyObject* py_iau_r_pretty(PyObject*, PyObject* args) {
    PyObject* oout;
    double lo, hi, n, min_n;
    if (!PyArg_ParseTuple(args, "ddddO:iau_r_pretty", &lo, &hi, &n, &min_n, &oout)) return nullptr;
    const double par[5] = {0, lo, hi, n, min_n};
    return ext::rv_call("iau_r_pretty", 65, nullptr, oout,
                        [&](int64_t /* nx */, const double* /* x */, int64_t nout, double* out) {
        return simlev::rv_svix_0(0, nullptr, 5, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_iau_methods[] = {
    {"iau_r_pretty", py_iau_r_pretty, METH_VARARGS, "iau_r_pretty(lo, hi, n, min_n, out): op 65 Art 0"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */

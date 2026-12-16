/* python/src/_ext_boo_research.cpp -- Hüllen der Rechenarten des Bereichs BOO im Modul simlev._ext
 * (Methodentabelle simlev_ext_boo_research_methods am Ende, zusammengeführt in _ext.cpp). Eigene Übersetzungseinheit
 * neben _ext_boo.cpp, damit die Einheit der Bootstrap-Rechnung unverändert bleibt. */

#include "_ext_common.h"
/* slk_boo_research.h nur fuer die Rechenarten des Bereichs: die uebrigen statischen Kerne bleiben hier ungenutzt (ohne
 * Warnung) */
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "core/slk_boo_research.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

// ---------------------------------------------------------------------------
// Rechenarten des Bereichs (core/slk_boo_research.h), je Rechenart bzw. Unterform
// eine Funktion mit benannten Argumenten (Rahmen ext::rv_call in _ext_common.h; Python-Seite in _boo_bootstrap.py,
// _boo_planning.py, _ueb_bootstrap.py und _pz_boo.py)
// ---------------------------------------------------------------------------

namespace {

// boo_block_length(x, T, k, umformung, endlich, out): Blocklaenge nach Politis und White von bootstrap_block_length und
// .pw_block (op 31): x = X (T x k, spaltenweise), umformung 0 keine / 1 Betrag / 2 Quadrat der Abweichung vom Mittel,
// endlich 0/1 (nur endliche Werte je Spalte) -> out 2 k (je Spalte stationary, circular; rv_block_length)
PyObject* py_boo_block_length(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, k, umformung, endlich;
    if (!PyArg_ParseTuple(args, "OddddO:boo_block_length", &ox, &T, &k, &umformung, &endlich, &oout)) return nullptr;
    const double par[4] = {T, k, umformung, endlich};
    return ext::rv_call("boo_block_length", 31, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_31(nx, x, 4, par, nout, out, nullptr);
    });
}

// boo_wprob(x, n1, n2, richtung, intervall, out): Wahrscheinlichkeit mit Gewichten von bootstrap_probability (op 33
// Form 0): x = (v (n1, 1/0/NA), w (n2)), richtung 0..2 (ohne Wirkung), intervall 0/1 (Wilson-Intervall 95 % dahinter)
// -> out 6 bzw. 8 (rv_wprob_v, rv_wilson)
PyObject* py_boo_wprob(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n1, n2, richtung, intervall;
    if (!PyArg_ParseTuple(args, "OddddO:boo_wprob", &ox, &n1, &n2, &richtung, &intervall, &oout)) return nullptr;
    const double par[5] = {0, n1, n2, richtung, intervall};
    return ext::rv_call("boo_wprob", 33, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_33(nx, x, 5, par, nout, out, nullptr);
    });
}

// boo_wprob_paired(x, n1, n2, richtung, intervall, out): Gepaarter Vergleich von summary() einer Studie (op 33 Form 1):
// x = (a, b, w je n1), n2 = n1, richtung 0 groesser / 1 kleiner / 2 neutral, intervall 0/1 (Wilson-Intervall 95 %
// dahinter) -> out 10 bzw. 12 (rv_wprob_paired, rv_wilson)
PyObject* py_boo_wprob_paired(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n1, n2, richtung, intervall;
    if (!PyArg_ParseTuple(args, "OddddO:boo_wprob_paired", &ox, &n1, &n2, &richtung, &intervall, &oout)) return nullptr;
    const double par[5] = {1, n1, n2, richtung, intervall};
    return ext::rv_call("boo_wprob_paired", 33, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_33(nx, x, 5, par, nout, out, nullptr);
    });
}

// boo_ess(x, method, n, nq, nd, tm, out): Effektive Stichprobengroesse von .calculate_ess (op 42): x = (q (nq), d
// (nd)), method 0..14 (Verfahren), n, tm 0/1 (mit Uebergangsmatrix) -> out 1 (rv_ess)
PyObject* py_boo_ess(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double method, n, nq, nd, tm;
    if (!PyArg_ParseTuple(args, "OdddddO:boo_ess", &ox, &method, &n, &nq, &nd, &tm, &oout)) return nullptr;
    const double par[5] = {method, n, nq, nd, tm};
    return ext::rv_call("boo_ess", 42, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_op_42(nx, x, 5, par, nout, out, nullptr);
    });
}

// boo_weights(x, out): Gewichte w / sum(w) * length(w) (op 56 Art 0) -> out nx
PyObject* py_boo_weights(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:boo_weights", &ox, &oout)) return nullptr;
    const double par[1] = {0};
    return ext::rv_call("boo_weights", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_0(nx, x, 1, par, nout, out);
    });
}

// boo_tries(x, n, out): Versuche von bootstrap() (op 56 Art 1): x = (Versuche (n), Erfolg 1/0 (n)) -> out 5 (Versuche,
// Erfolge, ungueltige, Anteil, Prozent)
PyObject* py_boo_tries(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n;
    if (!PyArg_ParseTuple(args, "OdO:boo_tries", &ox, &n, &oout)) return nullptr;
    const double par[2] = {1, n};
    return ext::rv_call("boo_tries", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_1(nx, x, 2, par, nout, out);
    });
}

// boo_mode_len(x, out): haeufigste Laenge, bei Gleichstand die kleinste (op 56 Art 2) -> out 1
PyObject* py_boo_mode_len(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:boo_mode_len", &ox, &oout)) return nullptr;
    const double par[1] = {2};
    return ext::rv_call("boo_mode_len", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_2(nx, x, 1, par, nout, out);
    });
}

// boo_auto_block(x, T, k, spalte, out): automatische Blocklaenge von .resolve_auto (op 56 Art 5): x = Bruttorenditen (T
// x k, spaltenweise), spalte 0 stationary / 1 circular -> out 1
PyObject* py_boo_auto_block(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double T, k, spalte;
    if (!PyArg_ParseTuple(args, "OdddO:boo_auto_block", &ox, &T, &k, &spalte, &oout)) return nullptr;
    const double par[4] = {5, T, k, spalte};
    return ext::rv_call("boo_auto_block", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_5(nx, x, 4, par, nout, out);
    });
}

// boo_mean_sample(x, out): Stichprobenmittel (Mittelregel; Drift garch) (op 56 Art 6) -> out 1
PyObject* py_boo_mean_sample(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    if (!PyArg_ParseTuple(args, "OO:boo_mean_sample", &ox, &oout)) return nullptr;
    const double par[1] = {6};
    return ext::rv_call("boo_mean_sample", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_6(nx, x, 1, par, nout, out);
    });
}

// boo_reset_check(x, n, k, out): Pruefung des Verfahrens reset (op 56 Art 7, sl_boot_reset_check): x = Bruttorenditen
// (n x k, spaltenweise) -> out 3 (Code, Zeile, Spalte)
PyObject* py_boo_reset_check(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double n, k;
    if (!PyArg_ParseTuple(args, "OddO:boo_reset_check", &ox, &n, &k, &oout)) return nullptr;
    const double par[3] = {7, n, k};
    return ext::rv_call("boo_reset_check", 56, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_boot_7(nx, x, 3, par, nout, out);
    });
}

// boo_pooled_setup(x, nc, years, ppy, periods, L, out): bootstrap_pooled (op 62 Art 4): x = Laendergewichte (nc) oder
// leer, years, ppy, periods und L (NaN = nicht gesetzt) -> out nc + 2 (L, Pfadlaenge, Laendergewichte / Summe)
PyObject* py_boo_pooled_setup(PyObject*, PyObject* args) {
    PyObject *ox, *oout;
    double nc, years, ppy, periods, L;
    if (!PyArg_ParseTuple(args, "OdddddO:boo_pooled_setup", &ox, &nc, &years, &ppy, &periods, &L,
                          &oout)) return nullptr;
    const double par[6] = {4, nc, years, ppy, periods, L};
    return ext::rv_call("boo_pooled_setup", 62, ox, oout,
                        [&](int64_t nx, const double* x, int64_t nout, double* out) {
        return simlev::rv_tsp_4(nx, x, 6, par, nout, out);
    });
}

}  // namespace

extern "C" {

PyMethodDef simlev_ext_boo_research_methods[] = {
    {"boo_block_length", py_boo_block_length, METH_VARARGS, "boo_block_length(x, T, k, umformung, endlich, out): op 31"},
    {"boo_wprob", py_boo_wprob, METH_VARARGS, "boo_wprob(x, n1, n2, richtung, intervall, out): op 33 Form 0"},
    {"boo_wprob_paired", py_boo_wprob_paired, METH_VARARGS, "boo_wprob_paired(x, n1, n2, richtung, intervall, out): op 33 Form 1"},
    {"boo_ess", py_boo_ess, METH_VARARGS, "boo_ess(x, method, n, nq, nd, tm, out): op 42"},
    {"boo_weights", py_boo_weights, METH_VARARGS, "boo_weights(x, out): op 56 Art 0"},
    {"boo_tries", py_boo_tries, METH_VARARGS, "boo_tries(x, n, out): op 56 Art 1"},
    {"boo_mode_len", py_boo_mode_len, METH_VARARGS, "boo_mode_len(x, out): op 56 Art 2"},
    {"boo_auto_block", py_boo_auto_block, METH_VARARGS, "boo_auto_block(x, T, k, spalte, out): op 56 Art 5"},
    {"boo_mean_sample", py_boo_mean_sample, METH_VARARGS, "boo_mean_sample(x, out): op 56 Art 6"},
    {"boo_reset_check", py_boo_reset_check, METH_VARARGS, "boo_reset_check(x, n, k, out): op 56 Art 7"},
    {"boo_pooled_setup", py_boo_pooled_setup, METH_VARARGS, "boo_pooled_setup(x, nc, years, ppy, periods, L, out): op 62 Art 4"},
    {NULL, NULL, 0, NULL}
};

}  /* extern "C" */
